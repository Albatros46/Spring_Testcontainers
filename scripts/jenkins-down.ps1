
$composeFile = Join-Path $PSScriptRoot '..\jenkins\compose.yaml'
docker compose -f $composeFile down
$exitCode = $LASTEXITCODE

$remainingVolumes = docker volume ls -q --filter name=sta-jenkins

if ($remainingVolumes) {
    Write-Output "Remaining volumes: $($remainingVolumes -join ', ')"
} else {
    Write-Output "No remaining volumes."
}

exit $exitCode
