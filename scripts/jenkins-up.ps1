
$repoRoot = Split-Path -Parent $PSScriptRoot
$jenkinsEnvPath = Join-Path $repoRoot "jenkins/.env"
$jenkinsEnvExamplePath = Join-Path $repoRoot "jenkins/.env.example"
$jenkinsSecretsDir = Join-Path $repoRoot "jenkins/secrets"
$jenkinsAgentKeyPath = Join-Path $jenkinsSecretsDir "agent_key"
$jenkinsAgentPubKeyPath = Join-Path $jenkinsSecretsDir "agent_key.pub"
$jenkinsComposePath = Join-Path $repoRoot "jenkins/compose.yaml"

if (-Not (Test-Path $jenkinsEnvPath)) {
    Copy-Item $jenkinsEnvExamplePath $jenkinsEnvPath
}

# Docker creates an empty directory at a missing bind-mount source; remove such a placeholder first.
if ((Test-Path -PathType Container $jenkinsAgentKeyPath) -and -not (Get-ChildItem $jenkinsAgentKeyPath -Force)) { Remove-Item -Force $jenkinsAgentKeyPath }
if (-Not (Test-Path -PathType Leaf $jenkinsAgentKeyPath)) {
    New-Item -Path $jenkinsSecretsDir -ItemType Directory -Force | Out-Null
    # PowerShell 5.1 drops the empty -N "" argument when calling ssh-keygen directly, so go through cmd.exe.
    $keygenCmd = 'ssh-keygen -t ed25519 -N "" -C sta-jenkins-agent -f "' + $jenkinsAgentKeyPath + '" -q'
    & cmd.exe /d /c $keygenCmd | Out-Null
    if ($LASTEXITCODE -ne 0) { Write-Output 'ssh-keygen failed'; exit 1 }
}

# Fixed agent host key: the controller pins its public key, so it must survive container restarts.
$hostKeyPath = Join-Path $jenkinsSecretsDir "ssh_host_ed25519_key"
if ((Test-Path -PathType Container $hostKeyPath) -and -not (Get-ChildItem $hostKeyPath -Force)) { Remove-Item -Force $hostKeyPath }
if (-Not (Test-Path -PathType Leaf $hostKeyPath)) {
    New-Item -Path $jenkinsSecretsDir -ItemType Directory -Force | Out-Null
    $hostKeygen = 'ssh-keygen -t ed25519 -N "" -C sta-jenkins-agent-host -f "' + $hostKeyPath + '" -q'
    & cmd.exe /d /c $hostKeygen | Out-Null
    if ($LASTEXITCODE -ne 0) { Write-Output 'host key generation failed'; exit 1 }
}
$hostPublicKey = (Get-Content "$hostKeyPath.pub" -Raw).Trim()
$publicKey = (Get-Content $jenkinsAgentPubKeyPath -Raw).TrimEnd("`r", "`n")
$envLines = Get-Content $jenkinsEnvPath
$updatedEnvLines = $envLines | ForEach-Object {
    if ($_ -match '^JENKINS_AGENT_SSH_PUBKEY=') {
        "JENKINS_AGENT_SSH_PUBKEY=$publicKey"
    } elseif ($_ -match '^JENKINS_AGENT_HOST_PUBKEY=') {
        "JENKINS_AGENT_HOST_PUBKEY=$hostPublicKey"
    } else {
        $_
    }
}
[IO.File]::WriteAllLines($jenkinsEnvPath, $updatedEnvLines, [Text.UTF8Encoding]::new($false))

docker compose -f $jenkinsComposePath up -d --build
if ($LASTEXITCODE -ne 0) { Write-Output 'docker compose up failed'; exit 1 }

$startTime = Get-Date
while ((Get-Date) -lt $startTime.AddMinutes(6)) {
    try {
        $inspect = docker inspect --format '{{.State.Health.Status}}' sta-jenkins-controller 2>$null
        if ($inspect -eq 'healthy') {
            Write-Output "UI URL: http://127.0.0.1:8080/"
            Write-Output "Agent container sta-jenkins-agent was started."
            exit 0
        }
    } catch {
        # Container does not exist or cannot be inspected yet; treat as not healthy
    }
    Start-Sleep -Seconds 10
}

Write-Output "Jenkins controller did not become healthy within the timeout period."
exit 1
