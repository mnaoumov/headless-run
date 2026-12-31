<#
.SYNOPSIS
Packs the Chocolatey package from the three released executables.

.DESCRIPTION
Stages packaging/chocolatey with the executables of -ReleaseDirectory (headless-run-win-x64.exe, -win-x86.exe and
-win-arm64.exe, each beside its .sha256 file), the license and a VERIFICATION.txt with their checksums, and runs
`choco pack`. An executable that does not match its .sha256 file stops the script. Prints the path of the package.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string] $Version,
    [Parameter(Mandatory)]
    [string] $ReleaseDirectory,
    [string] $OutputDirectory = (Join-Path -Path ($PSScriptRoot | Split-Path -Parent) -ChildPath 'artifacts/chocolatey')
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

$repo = $PSScriptRoot | Split-Path -Parent
$staging = Join-Path -Path $OutputDirectory -ChildPath 'staging'
if (Test-Path -LiteralPath $staging) {
    Remove-Item -LiteralPath $staging -Recurse -Force
}
New-Item -ItemType Directory -Path $OutputDirectory -Force | Out-Null
Copy-Item -LiteralPath (Join-Path -Path $repo -ChildPath 'packaging/chocolatey') -Destination $staging -Recurse
$tools = Join-Path -Path $staging -ChildPath 'tools'

$checksums = foreach ($rid in @('win-x64', 'win-x86', 'win-arm64')) {
    $name = "headless-run-$rid.exe"
    $source = Join-Path -Path $ReleaseDirectory -ChildPath $name
    $published = ((Get-Content -LiteralPath "$source.sha256" -Raw) -split '\s+')[0]
    $actual = (Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($actual -ne $published) {
        throw "$name has the SHA-256 $actual, but its .sha256 file says $published"
    }
    Copy-Item -LiteralPath $source -Destination $tools
    [IO.File]::WriteAllText((Join-Path -Path $tools -ChildPath "$name.ignore"), '')
    "$actual  $name"
}
[IO.File]::WriteAllText((Join-Path -Path $tools -ChildPath 'headless-run.exe.ignore'), '')

$license = Get-Content -LiteralPath (Join-Path -Path $repo -ChildPath 'LICENSE') -Raw
[IO.File]::WriteAllText((Join-Path -Path $tools -ChildPath 'LICENSE.txt'), "From: https://github.com/mnaoumov/headless-run/blob/v$Version/LICENSE`n`n$license")
$verification = @"
VERIFICATION

Verification is intended to assist the Chocolatey moderators and community in verifying that this package's contents are trustworthy.

The author of headless-run publishes this package. Its executables are the ones of the GitHub release, unchanged:
https://github.com/mnaoumov/headless-run/releases/tag/v$Version

SHA-256:
$($checksums -join "`n")

To verify them:
1. Download the three executables from the release page. The .sha256 file beside each one holds the same checksum.
2. Compare their checksums with the files in this package, for example with
   Get-FileHash -Algorithm SHA256 headless-run-win-x64.exe

The install script copies the executable for the machine's architecture to headless-run.exe.
"@
[IO.File]::WriteAllText((Join-Path -Path $tools -ChildPath 'VERIFICATION.txt'), $verification.ReplaceLineEndings("`n") + "`n")

choco pack (Join-Path -Path $staging -ChildPath 'headless-run.nuspec') --version $Version --output-directory $OutputDirectory --limit-output | Write-Host
if ($LASTEXITCODE -ne 0) {
    throw "choco pack failed with exit code $LASTEXITCODE"
}
Join-Path -Path $OutputDirectory -ChildPath "headless-run.$Version.nupkg" | Resolve-Path | ForEach-Object -MemberName Path
