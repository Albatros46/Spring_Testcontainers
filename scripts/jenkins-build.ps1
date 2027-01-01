
param([switch]$BreakDb, [string]$Job = "spring-testcontainers")

# Read Jenkins admin credentials from jenkins/.env
$jenkinsEnvPath = Join-Path (Get-Location).Path "jenkins/.env"
if (-not (Test-Path $jenkinsEnvPath)) {
    Write-Error "Jenkins environment file not found at $jenkinsEnvPath"
    exit 1
}

$JENKINS_ADMIN_ID = $null
$JENKINS_ADMIN_PASSWORD = $null
foreach ($line in Get-Content $jenkinsEnvPath) {
    $trimmed = $line.Trim()
    if ($trimmed -eq "" -or $trimmed.StartsWith("#")) { continue }
    $idx = $trimmed.IndexOf("=")
    if ($idx -lt 1) { continue }
    $name = $trimmed.Substring(0, $idx).Trim()
    $value = $trimmed.Substring($idx+1).Trim()
    if ($name -eq "JENKINS_ADMIN_ID") { $JENKINS_ADMIN_ID = $value }
    if ($name -eq "JENKINS_ADMIN_PASSWORD") { $JENKINS_ADMIN_PASSWORD = $value }
}

if (-not $JENKINS_ADMIN_ID -or -not $JENKINS_ADMIN_PASSWORD) {
    Write-Error "JENKINS_ADMIN_ID or JENKINS_ADMIN_PASSWORD not found in jenkins/.env"
    exit 1
}

$baseUrl = "http://127.0.0.1:8080"
$authString = "$JENKINS_ADMIN_ID`:$JENKINS_ADMIN_PASSWORD"
$authHeader = "Basic $([Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes($authString)))"

# Get crumb
$crumbResponse = Invoke-WebRequest -Uri "$baseUrl/crumbIssuer/api/json" -Method Get -Headers @{ Authorization = $authHeader } -UseBasicParsing -SessionVariable jsess
if ($crumbResponse.StatusCode -ne 200) {
    Write-Error "Failed to get crumb from Jenkins"
    exit 1
}
$crumbData = $crumbResponse.Content | ConvertFrom-Json
$crumbRequestField = $crumbData.crumbRequestField
$crumb = $crumbData.crumb

# Set BREAK_DB param
if ($BreakDb) { $breakValue = "true" } else { $breakValue = "false" }

# Trigger build with parameter
$jobBuildUrl = "$baseUrl/job/$Job/buildWithParameters?BREAK_DB=$breakValue"
$headers = @{ Authorization = $authHeader }
$headers[$crumbRequestField] = $crumb

$buildResp = Invoke-WebRequest -Uri $jobBuildUrl -Method Post -Headers $headers -UseBasicParsing -WebSession $jsess -MaximumRedirection 0 -ErrorAction Stop
if ($buildResp.StatusCode -ne 201) {
    Write-Error "Failed to start Jenkins build"
    exit 1
}

# Parse queue item URL and ID
if ($buildResp.Headers.Location -match "/queue/item/(\d+)") {
    $queueId = $Matches[1]
} else {
    Write-Error "Unable to parse queue item ID"
    exit 1
}
$queueItemUrl = "$baseUrl/queue/item/$queueId/api/json"

$buildNumber = $null
$started = Get-Date
while ($true) {
    $queueItemResp = Invoke-WebRequest -Uri $queueItemUrl -Method Get -Headers @{ Authorization = $authHeader } -UseBasicParsing -WebSession $jsess
    $queueItem = $queueItemResp.Content | ConvertFrom-Json
    if ($queueItem.PSObject.Properties.Name -contains "executable" -and $queueItem.executable) {
        $buildNumber = $queueItem.executable.number
        break
    }
    Start-Sleep -Seconds 2
    if (((Get-Date) - $started).TotalMinutes -gt 5) {
        Write-Error "Queue item execution timed out"
        exit 1
    }
}

$buildUrl = "$baseUrl/job/$Job/$buildNumber/api/json"
$buildStarted = $false
$startTime = Get-Date
while ($true) {
    $buildResp = Invoke-WebRequest -Uri $buildUrl -Method Get -Headers @{ Authorization = $authHeader } -UseBasicParsing -WebSession $jsess
    $buildData = $buildResp.Content | ConvertFrom-Json
    if (-not $buildData.building) {
        break
    }
    if (-not $buildStarted -and $buildData.timestamp) { 
        $jobStartMs = $buildData.timestamp
        $buildStarted = $true 
    }
    Start-Sleep -Seconds 5
    if (((Get-Date) - $startTime).TotalMinutes -gt 30) {
        Write-Error "Build timed out"
        exit 1
    }
}

# Get duration from build JSON (ms)
$buildDurationMs = $buildData.duration
$buildDurationSec = [math]::Round($buildDurationMs / 1000, 1)
Write-Output ("Build result: $($buildData.result)")
Write-Output ("Duration: $buildDurationSec seconds")

# Get test report if available
$testReportUrl = "$baseUrl/job/$Job/$buildNumber/testReport/api/json"
try {
    $testResp = Invoke-WebRequest -Uri $testReportUrl -Method Get -Headers @{ Authorization = $authHeader } -UseBasicParsing -WebSession $jsess
    if ($testResp.StatusCode -eq 200) {
        $testData = $testResp.Content | ConvertFrom-Json
        $passCount = $testData.passCount
        $failCount = $testData.failCount
        $skipCount = $testData.skipCount
        Write-Output ("Test results: Passed=$passCount  Failed=$failCount  Skipped=$skipCount")
    }
} catch {}

if ($buildData.result -eq "SUCCESS") {
    exit 0
} else {
    exit 1
}
