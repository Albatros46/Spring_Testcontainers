# Full verify (tests + JaCoCo check), SonarQube analysis, then the gate status and measures from the API.
# Needs sonar-up.ps1 to have run once (sonar/.env with SONAR_TOKEN). The token is never printed.
# Exit codes: 0 verify and gate OK, 1 verify failed, 2 SonarQube not reachable, no token or API read failed, 3 gate ERROR, 4 analysis failed, 64 wrong usage.
# -ReportOnly: skip verify and analysis, only read the gate, measures and hotspots of the last analysis.
param(
    [switch]$ReportOnly,
    [Parameter(ValueFromRemainingArguments = $true)] [string[]]$Rest
)
if ($Rest) {
    if ($Rest.Count -eq 1 -and $Rest[0] -ceq '--report-only') {
        $ReportOnly = $true
    } else {
        Write-Output 'Usage: scripts\quality.ps1 [-ReportOnly]'
        exit 64
    }
}
$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
$sonarDir = Join-Path $root 'sonar'
$envPath = Join-Path $sonarDir '.env'
$projectKey = 'io.github.albatros46:spring-testcontainers'
$mavenRepo = 'E:\maven-home\repository'
$scanner = 'org.sonarsource.scanner.maven:sonar-maven-plugin:5.9.0.7382:sonar'

function Get-EnvValue([string]$key) {
    $line = Get-Content $envPath | Where-Object { $_ -match "^$key=" } | Select-Object -First 1
    if ($line) { return $line.Substring($key.Length + 1) }
    return ''
}

if (-not (Test-Path $envPath)) {
    Write-Output 'sonar/.env is missing. Run scripts\sonar-up.ps1 first.'
    exit 2
}
$token = Get-EnvValue 'SONAR_TOKEN'
if ($token -eq '') {
    Write-Output 'SONAR_TOKEN is empty in sonar/.env. Run scripts\sonar-up.ps1 first.'
    exit 2
}
$env:SONAR_TOKEN = $token
$env:SONAR_HOST_URL = 'http://127.0.0.1:9000'
$base = $env:SONAR_HOST_URL
$auth = 'Basic ' + [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes("$($token):"))

try {
    $status = Invoke-RestMethod -Uri "$base/api/system/status" -TimeoutSec 10
    if ($status.status -ne 'UP') { throw 'not UP' }
} catch {
    Write-Output 'SonarQube is not UP at 127.0.0.1:9000. Run scripts\sonar-up.ps1.'
    exit 2
}

Set-Location $root

$verifyExit = 0
$analysisExit = 0

function Invoke-Api([string]$Uri, [string]$What) {
    try {
        return Invoke-RestMethod -Uri $Uri -Headers @{ Authorization = $auth } -TimeoutSec 60
    } catch {
        Write-Output "SonarQube API call failed or returned unexpected JSON: $What"
        if ($script:verifyExit -ne 0) { exit 1 }
        if ($script:analysisExit -ne 0) { exit 4 }
        exit 2
    }
}

if (-not $ReportOnly) {
    # Maven writes warnings to stderr; with 'Stop' PowerShell would end the script on them, so only the exit code counts here.
    $savedPreference = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    & "$root\mvnw.cmd" -B "-Dmaven.repo.local=$mavenRepo" clean verify 2>&1 | Out-Host
    $verifyExit = $LASTEXITCODE
    Write-Output "verify exit code: $verifyExit"

    if ($verifyExit -eq 0) {
        & "$root\mvnw.cmd" -B "-Dmaven.repo.local=$mavenRepo" $scanner 2>&1 | Out-Host
        $analysisExit = $LASTEXITCODE
        Write-Output "sonar analysis exit code (gate wait on): $analysisExit"
    }
    $ErrorActionPreference = $savedPreference
}

$gate = Invoke-Api "$base/api/qualitygates/project_status?projectKey=$projectKey" 'quality gate'
Write-Output "Quality gate: $($gate.projectStatus.status)"
foreach ($c in $gate.projectStatus.conditions) {
    Write-Output ("  {0,-28} {1,-6} actual={2} threshold={3}" -f $c.metricKey, $c.status, $c.actualValue, $c.errorThreshold)
}

$metrics = 'coverage,branch_coverage,line_coverage,duplicated_lines_density,bugs,vulnerabilities,code_smells,security_hotspots,reliability_rating,security_rating,sqale_rating'
$measures = Invoke-Api "$base/api/measures/component?component=$projectKey&metricKeys=$metrics" 'measures'
Write-Output 'Measures:'
foreach ($m in $measures.component.measures) {
    Write-Output ("  {0,-28} {1}" -f $m.metric, $m.value)
}

$hotspots = Invoke-Api "$base/api/hotspots/search?project=$projectKey&status=TO_REVIEW&ps=500" 'hotspots'
Write-Output "Security hotspots to review: $($hotspots.paging.total)"
$hotspots.hotspots | Group-Object { $_.ruleKey } | ForEach-Object { Write-Output ("  {0}: {1}" -f $_.Name, $_.Count) }

if ($verifyExit -ne 0) { exit 1 }
if ($analysisExit -ne 0 -and $gate.projectStatus.status -eq 'ERROR') { exit 3 }
if ($analysisExit -ne 0) { exit 4 }
exit 0
