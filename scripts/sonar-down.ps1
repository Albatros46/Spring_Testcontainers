# Stops the local SonarQube stack. Volumes are kept (no -v): the analysis history stays on disk.
$ErrorActionPreference = 'Stop'
Set-Location (Join-Path (Split-Path -Parent $PSScriptRoot) 'sonar')
$output = cmd /c "docker compose down 2>&1"
if ($LASTEXITCODE -ne 0) {
    Write-Output 'docker compose down failed:'
    Write-Output $output
    exit 1
}
Write-Output 'SonarQube stack stopped. Volumes kept.'
exit 0
