$ErrorActionPreference = 'Stop'

$toolsPath = Split-Path -Path $MyInvocation.MyCommand.Definition -Parent
$pathType = if (Test-ProcessAdminRights) { 'Machine' } else { 'User' }
Uninstall-ChocolateyPath -PathToUninstall $toolsPath -PathType $pathType
