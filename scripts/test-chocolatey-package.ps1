<#
.SYNOPSIS
Installs, runs, upgrades and uninstalls the Chocolatey package on a CI machine.

.DESCRIPTION
Packs -ReleaseDirectory twice, as version 0.0.1 and as -Version, installs the first and upgrades to the second. After
each step it checks that no shim exists, that PATH holds the package's folder once, that the installed launcher is the
one for this machine's architecture, and that a caller that finds it on PATH waits for the job and gets its exit code.
The uninstall must remove the folder and the PATH entry. It changes the machine, so it runs only with CI set.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string] $Version,
    [Parameter(Mandatory)]
    [string] $ReleaseDirectory
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
trap {
    # $Error[0] reports the real fault line; a different exception there means it is stale.
    if ($Error.Count -gt 0 -and $Error[0] -is [System.Management.Automation.ErrorRecord] -and [object]::ReferenceEquals($Error[0].Exception, $_.Exception)) {
        throw $Error[0]
    }
    throw $_
}

if (-not $env:CI -or $env:CI -eq 'false') {
    throw 'This test installs a package and edits the machine PATH, so it runs only on a CI machine (CI is not set)'
}

$jobExitCode = 7
$jobSeconds = 2
$installedFolder = Join-Path -Path $env:ChocolateyInstall -ChildPath 'lib/headless-run/tools' | ForEach-Object { [IO.Path]::GetFullPath($_) }
$launcher = Join-Path -Path $installedFolder -ChildPath 'headless-run.exe'
$shim = Join-Path -Path $env:ChocolateyInstall -ChildPath 'bin/headless-run*.exe'
$output = Join-Path -Path $env:RUNNER_TEMP -ChildPath 'chocolatey-package'

function Assert-That([bool] $Condition, [string] $Message) {
    if (-not $Condition) {
        throw "FAILED: $Message"
    }
    Write-Host "ok: $Message"
}

function Get-PathEntry([string] $Scope) {
    [Environment]::GetEnvironmentVariable('Path', $Scope) -split ';' | Where-Object { $_.TrimEnd('\') -eq $installedFolder }
}

function Invoke-Choco([string[]] $Arguments) {
    choco @Arguments --yes --no-progress | Write-Host
    if ($LASTEXITCODE -ne 0) {
        throw "choco $($Arguments[0]) failed with exit code $LASTEXITCODE"
    }
}

function Assert-Installed([string] $Step) {
    $rid = switch ([Runtime.InteropServices.RuntimeInformation]::OSArchitecture) {
        'X64' { 'win-x64' }
        'Arm64' { 'win-arm64' }
        default { 'win-x86' }
    }
    $expected = (Get-FileHash -LiteralPath (Join-Path -Path $ReleaseDirectory -ChildPath "headless-run-$rid.exe")).Hash
    Assert-That ((Get-FileHash -LiteralPath $launcher).Hash -eq $expected) "${Step}: headless-run.exe is the $rid executable"
    Assert-That (-not (Test-Path -Path $shim)) "${Step}: no shim"
    Assert-That (@(Get-PathEntry -Scope Machine).Count -eq 1) "${Step}: PATH holds the folder once"

    # A batch file waits for a windowless program and gets its exit code, as a shim would not.
    $batch = Join-Path -Path $output -ChildPath 'call.cmd'
    [IO.File]::WriteAllText($batch, "@headless-run -- cmd /c `"ping -n $($jobSeconds + 1) 127.0.0.1 >nul & exit $jobExitCode`"`r`n@exit /b %ERRORLEVEL%`r`n")
    $savedPath = $env:Path
    $env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine')
    try {
        $elapsed = Measure-Command { cmd /c $batch | Out-Host }
        $code = $LASTEXITCODE
    }
    finally {
        $env:Path = $savedPath
    }
    Assert-That ($code -eq $jobExitCode) "${Step}: the job's exit code reaches the caller (got $code)"
    Assert-That ($elapsed.TotalSeconds -ge ($jobSeconds - 0.5)) "${Step}: the caller waits for the job"
}

$pack = Join-Path -Path $PSScriptRoot -ChildPath 'pack-chocolatey.ps1'
foreach ($packed in @('0.0.1', $Version)) {
    & $pack -Version $packed -ReleaseDirectory $ReleaseDirectory -OutputDirectory $output | Write-Host
}

Invoke-Choco @('install', 'headless-run', '--version=0.0.1', "--source=$output")
Assert-Installed 'install'
Invoke-Choco @('upgrade', 'headless-run', "--version=$Version", "--source=$output")
Assert-Installed 'upgrade'
$installedNuspec = Get-Content -LiteralPath (Join-Path -Path $env:ChocolateyInstall -ChildPath 'lib/headless-run/headless-run.nuspec') -Raw
Assert-That ($installedNuspec.Contains("<releaseNotes>https://github.com/mnaoumov/headless-run/releases/tag/v$Version</releaseNotes>")) 'upgrade: the release notes link names the version'
# An unelevated install writes the user's PATH, and an elevated uninstall must clear that entry too.
[Environment]::SetEnvironmentVariable('Path', "$([Environment]::GetEnvironmentVariable('Path', 'User'));$installedFolder", 'User')
Invoke-Choco @('uninstall', 'headless-run')
Assert-That (-not (Test-Path -LiteralPath $installedFolder)) 'uninstall: the folder is gone'
Assert-That (@(Get-PathEntry -Scope Machine).Count -eq 0) 'uninstall: the machine PATH entry is gone'
Assert-That (@(Get-PathEntry -Scope User).Count -eq 0) 'uninstall: the user PATH entry is gone'
