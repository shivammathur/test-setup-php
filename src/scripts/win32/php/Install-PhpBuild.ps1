Function Install-PhpBuild($Context) {
  if ([version]$Context.Version -lt [version]$Context.Config.minimumX64 -and !(Get-Module -ListAvailable -Name VcRedist)) {
    Install-PSPackage VcRedist VcRedist-4.1.527\VcRedist\VcRedist "$github/aaronparker/VcRedist/archive/v4.1.527.zip" Get-VcList
  }
  try {
    Install-PhpFromCache $Context
  } catch {
    Write-Verbose "Falling back to Install-Php: $_"
    Install-Php -Version $Context.Version -Architecture $Context.Architecture -ThreadSafe $Context.ThreadSafe -InstallVC -Path $Context.PhpDir -TimeZone UTC -InitialPhpIni production -Force
  }
}
