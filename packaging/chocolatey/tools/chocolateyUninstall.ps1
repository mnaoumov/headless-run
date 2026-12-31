$ErrorActionPreference = 'Stop'

$toolsPath = Split-Path -Path $MyInvocation.MyCommand.Definition -Parent

# The install may have run with other rights than this uninstall, so clear every scope this process can write.
Uninstall-ChocolateyPath -PathToUninstall $toolsPath -PathType User
if (Test-ProcessAdminRights) {
    Uninstall-ChocolateyPath -PathToUninstall $toolsPath -PathType Machine
}
