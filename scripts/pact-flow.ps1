# Local Pact flow: broker -> consumer tests -> publish -> provider verification -> can-i-deploy.
# Run from anywhere: powershell -ExecutionPolicy Bypass -File scripts\pact-flow.ps1
# PACT_BREAK=1 runs the breaking-change demo: the consumer expects shelfMark, the provider does not return it.
# Exit 0 = the flow did what was expected (green, or the expected red with PACT_BREAK=1). Exit 1 = otherwise.

$ErrorActionPreference = 'Continue'
$startTime = Get-Date
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path

$pactUser = if ($env:PACT_BROKER_USERNAME) { $env:PACT_BROKER_USERNAME } else { 'pact-local' }
$pactPass = if ($env:PACT_BROKER_PASSWORD) { $env:PACT_BROKER_PASSWORD } else { 'local-only-not-a-secret' }
$broker = 'http://127.0.0.1:9292'
$brokerInNetwork = 'http://pact-broker:9292'
$network = 'h37-contract'
$pactsDir = Join-Path $root 'consumer\target\pacts'
$cliImage = 'pactfoundation/pact-cli@sha256:72f1df83a7c42abd02e69a0fa21c3adc037d72c2852daa9f2910bb35617b207b'
$version = (& git -c safe.directory=* rev-parse HEAD).Trim()
$branch = (& git -c safe.directory=* rev-parse --abbrev-ref HEAD).Trim()
$pactBreak = ($env:PACT_BREAK -eq '1')
$breakArg = '-Dpact.break=' + $pactBreak.ToString().ToLower()

$failed = New-Object System.Collections.Generic.List[string]
$providerRed = $false
$verdicts = @{}

function Invoke-Step([string]$name, [scriptblock]$block) {
    Write-Output "== step: $name"
    $global:LASTEXITCODE = 0
    & $block
    if ($global:LASTEXITCODE -ne 0) {
        Write-Output "!! step failed: $name"
        $failed.Add($name)
    }
}

Write-Output "version=$version branch=$branch pact_break=$pactBreak"

try {
    Invoke-Step 'start broker' {
        & docker compose -f (Join-Path $root 'pact\compose.yaml') up -d --wait
    }

    Invoke-Step 'consumer tests' {
        & "$root\mvnw.cmd" -B -f "$root\consumer\pom.xml" clean verify $breakArg
    }

    Invoke-Step 'publish pacts' {
        $pactsPath = (Resolve-Path $pactsDir).Path
        $pactsMount = "${pactsPath}:/pacts"
        & docker run --rm --network $network -v $pactsMount $cliImage broker publish /pacts --consumer-app-version $version --branch $branch --broker-base-url $brokerInNetwork --broker-username $pactUser --broker-password $pactPass
    }

    # Provider verification: the broker-source test must really run. A missing or failing report counts as red.
    $global:LASTEXITCODE = 0
    Write-Output '== step: provider verification with publishing'
    $report = Join-Path $root 'target\surefire-reports\io.github.albatros46.loans.contract.LoanServiceBrokerContractTest.txt'
    if (Test-Path $report) { Remove-Item $report -Force }
    # contract verification only - coverage is measured by the full verify
    & "$root\mvnw.cmd" -B -f "$root\pom.xml" verify "-Djacoco.skip=true" "-Dpactbroker.url=$broker" "-Dpactbroker.auth.username=$pactUser" "-Dpactbroker.auth.password=$pactPass" "-Dpact.provider.version=$version" "-Dpact.provider.branch=$branch" "-Dpact.verifier.publishResults=true" "-Dtest=LoanServiceBrokerContractTest" "-Dsurefire.failIfNoSpecifiedTests=false"
    # One test template runs once per Pact interaction (5 here): require a positive count, no failures, errors or skips.
    $passed = (Test-Path $report) -and ((Get-Content $report) -match '^Tests run: [1-9][0-9]*, Failures: 0, Errors: 0, Skipped: 0').Count -gt 0
    if (-not $passed) {
        Write-Output 'provider verification is RED (report missing or not a clean single run)'
        $script:providerRed = $true
    }

    Write-Output '== step: create environment if missing'
    $envOut = (& docker run --rm --network $network $cliImage broker create-environment --name production --broker-base-url $brokerInNetwork --broker-username $pactUser --broker-password $pactPass 2>&1) | Out-String
    if ($global:LASTEXITCODE -ne 0 -and $envOut -notmatch 'already (exists|used)') {
        Write-Output "create-environment failed: $envOut"
        $failed.Add('create environment')
    }

    foreach ($p in @('loan-service', 'front-desk-client')) {
        Write-Output "== step: can-i-deploy $p"
        & docker run --rm --network $network $cliImage broker can-i-deploy --pacticipant $p --version $version --to-environment production --broker-base-url $brokerInNetwork --broker-username $pactUser --broker-password $pactPass
        $yes = ($global:LASTEXITCODE -eq 0)
        $verdicts[$p] = $yes
        Write-Output "can-i-deploy $p => $(if ($yes) { 'YES' } else { 'NO' })"
        if ($yes -and $p -eq 'loan-service') {
            # Local simulation: the verified provider version is recorded as deployed, so the consumer check has something to compare against.
            & docker run --rm --network $network $cliImage broker record-deployment --pacticipant loan-service --version $version --environment production --broker-base-url $brokerInNetwork --broker-username $pactUser --broker-password $pactPass
            if ($global:LASTEXITCODE -ne 0) { $failed.Add('record deployment') }
        }
    }
}
finally {
    Write-Output '== step: stop broker (no -v: the data is ephemeral anyway)'
    & docker compose -f (Join-Path $root 'pact\compose.yaml') down | Out-Host
}

$duration = [math]::Round(((Get-Date) - $startTime).TotalSeconds, 1)
Write-Output "== flow duration: $duration s"

$noList = @($verdicts.Keys | Where-Object { -not $verdicts[$_] })
$expectedRed = ($providerRed -or ($noList.Count -gt 0))

if ($pactBreak) {
    if ($expectedRed -and $failed.Count -eq 0) {
        Write-Output "FLOW GREEN (PACT_BREAK=1: expected red; provider red=$providerRed; can-i-deploy NO for: $($noList -join ', '))"
        exit 0
    }
    Write-Output "FLOW RED (PACT_BREAK=1: expected red not produced, or unexpected failures: $($failed -join '; '); provider red=$providerRed)"
    exit 1
}

if ($failed.Count -eq 0 -and -not $providerRed -and $noList.Count -eq 0) {
    Write-Output 'FLOW GREEN'
    exit 0
}
Write-Output "FLOW RED (failed steps: $($failed -join '; '); provider red=$providerRed; can-i-deploy NO for: $($noList -join ', '))"
exit 1
