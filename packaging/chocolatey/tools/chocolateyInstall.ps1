$ErrorActionPreference = 'Stop'

$toolsPath = Split-Path -Path $MyInvocation.MyCommand.Definition -Parent

# Chocolatey's PowerShell is emulated on ARM64 and reports AMD64 in its environment; the registry has the real value.
$environmentKey = 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Environment'
$architecture = (Get-ItemProperty -Path $environmentKey -Name PROCESSOR_ARCHITECTURE).PROCESSOR_ARCHITECTURE
$rid = switch ($architecture) {
    'AMD64' { 'win-x64' }
    'ARM64' { 'win-arm64' }
    default { 'win-x86' }
}
if ($env:ChocolateyForceX86 -eq 'true') {
    $rid = 'win-x86'
}

Copy-Item -Path (Join-Path -Path $toolsPath -ChildPath "headless-run-$rid.exe") -Destination (Join-Path -Path $toolsPath -ChildPath 'headless-run.exe') -Force

# The .ignore files keep Chocolatey from making shims: its shim of a windowless program is a console program that
# returns at once with exit code 0. PATH leads to the launcher itself instead.
$pathType = if (Test-ProcessAdminRights) { 'Machine' } else { 'User' }
Install-ChocolateyPath -PathToInstall $toolsPath -PathType $pathType
