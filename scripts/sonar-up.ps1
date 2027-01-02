# Starts the local SonarQube Community Build and, on first start, sets the admin password,
# creates an analysis token and the quality gate portfolio-gate. Secrets go only to sonar/.env.
# Exit codes: 0 ok, 1 docker/compose failed, 2 not UP within 600 s, 3 admin password already changed.
$ErrorActionPreference = 'Stop'

$sonarDir = Join-Path (Split-Path -Parent $PSScriptRoot) 'sonar'
Set-Location $sonarDir
$envPath = Join-Path $sonarDir '.env'
$base = 'http://127.0.0.1:9000'

if (-not (Test-Path $envPath)) {
    Copy-Item (Join-Path $sonarDir '.env.example') $envPath
}

function Get-EnvValue([string]$key) {
    $line = Get-Content $envPath | Where-Object { $_ -match "^$key=" } | Select-Object -First 1
    if ($line) { return $line.Substring($key.Length + 1) }
    return ''
}

function Set-EnvValue([string]$key, [string]$value) {
    $lines = @(Get-Content $envPath | ForEach-Object { if ($_ -match "^$key=") { "$key=$value" } else { $_ } })
    Set-Content -Path $envPath -Value $lines -Encoding ascii
}

function New-Secret([int]$length) {
    $alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789!@#%^*-_=+'
    $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    $bytes = New-Object byte[] $length
    $rng.GetBytes($bytes)
    $rng.Dispose()
    return -join ($bytes | ForEach-Object { $alphabet[$_ % $alphabet.Length] })
}

try {
    docker info *> $null
    if ($LASTEXITCODE -ne 0) { throw 'docker info failed' }
} catch {
    Write-Output 'Docker is not running. Start Docker Desktop first.'
    exit 1
}

# First start: one random database password, used by Postgres and by SonarQube's JDBC connection.
if ((Get-EnvValue 'POSTGRES_PASSWORD') -eq '') {
    $dbPassword = New-Secret 32
    Set-EnvValue 'POSTGRES_PASSWORD' $dbPassword
    Set-EnvValue 'SONAR_JDBC_PASSWORD' $dbPassword
}

# Compose writes progress to stderr; run it through cmd so that text is not taken as an error.
$composeOutput = cmd /c "docker compose up -d 2>&1"
if ($LASTEXITCODE -ne 0) {
    Write-Output 'docker compose up failed:'
    Write-Output $composeOutput
    exit 1
}

$start = Get-Date
$up = $false
while (-not $up -and ((Get-Date) - $start).TotalSeconds -lt 600) {
    try {
        $status = Invoke-RestMethod -Uri "$base/api/system/status" -TimeoutSec 10
        if ($status.status -eq 'UP') { $up = $true }
    } catch {
        # not ready yet; keep polling
    }
    if (-not $up) { Start-Sleep -Seconds 5 }
}
if (-not $up) {
    Write-Output 'SonarQube did not reach status UP within 600 seconds.'
    exit 2
}
$startSeconds = [math]::Round(((Get-Date) - $start).TotalSeconds, 1)

$adminPassword = Get-EnvValue 'SONAR_ADMIN_PASSWORD'
if ($adminPassword -eq '') {
    $newPassword = New-Secret 24

    $defaultAuth = 'Basic ' + [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes('admin:admin'))
    try {
        Invoke-RestMethod -Uri "$base/api/users/change_password" -Method Post `
            -Headers @{ Authorization = $defaultAuth } `
            -Body @{ login = 'admin'; password = $newPassword; previousPassword = 'admin' } | Out-Null
    } catch {
        Write-Output 'The default admin login was refused: the admin password was already changed. Check sonar/.env by hand.'
        exit 3
    }
    Set-EnvValue 'SONAR_ADMIN_PASSWORD' $newPassword
    $adminPassword = $newPassword
}

$auth = 'Basic ' + [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes("admin:$adminPassword"))

if ((Get-EnvValue 'SONAR_TOKEN') -eq '') {
    $tokenResponse = Invoke-RestMethod -Uri "$base/api/user_tokens/generate" -Method Post `
        -Headers @{ Authorization = $auth } -Body @{ name = 'stc-analysis' }
    Set-EnvValue 'SONAR_TOKEN' $tokenResponse.token
}

$gate = $null
try {
    $gate = Invoke-RestMethod -Uri "$base/api/qualitygates/show?name=portfolio-gate" -Headers @{ Authorization = $auth }
} catch {
    $gate = $null
}

if ($null -eq $gate) {
    $created = Invoke-RestMethod -Uri "$base/api/qualitygates/create" -Method Post `
        -Headers @{ Authorization = $auth } -Body @{ name = 'portfolio-gate' }
    $gateId = $created.id
    $conditions = @(
        @('coverage', 'LT', '90'),
        @('duplicated_lines_density', 'GT', '3'),
        @('reliability_rating', 'GT', '1'),
        @('security_rating', 'GT', '1'),
        @('sqale_rating', 'GT', '1')
    )
    foreach ($c in $conditions) {
        Invoke-RestMethod -Uri "$base/api/qualitygates/create_condition" -Method Post `
            -Headers @{ Authorization = $auth } `
            -Body @{ gateName = 'portfolio-gate'; metric = $c[0]; op = $c[1]; error = $c[2] } | Out-Null
    }
    # SonarQube adds "new code" clean-as-you-code conditions on creation; the gate judges overall code only.
    $gate = Invoke-RestMethod -Uri "$base/api/qualitygates/show?name=portfolio-gate" -Headers @{ Authorization = $auth }
    foreach ($c in @($gate.conditions | Where-Object { $_.metric -like 'new_*' })) {
        Invoke-RestMethod -Uri "$base/api/qualitygates/delete_condition" -Method Post `
            -Headers @{ Authorization = $auth } -Body @{ id = $c.id } | Out-Null
    }
    $gate = Invoke-RestMethod -Uri "$base/api/qualitygates/show?name=portfolio-gate" -Headers @{ Authorization = $auth }
}

# Idempotent: make the gate the default for new projects on every run.
Invoke-RestMethod -Uri "$base/api/qualitygates/set_as_default" -Method Post `
    -Headers @{ Authorization = $auth } -Body @{ name = 'portfolio-gate' } | Out-Null

Write-Output "SonarQube status UP after $startSeconds s. Quality gate portfolio-gate present: $($null -ne $gate)."
exit 0
