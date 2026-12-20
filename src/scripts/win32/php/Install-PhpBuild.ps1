Function Install-PhpBuild($Context) {
  if ([version]$Context.Version -lt [version]$Context.Config.minimumX64 -and !(Get-Module -ListAvailable -Name VcRedist)) {
    $vc = $Context.Config.vcRedist
    Install-PSPackage VcRedist "VcRedist-$($vc.version)\VcRedist\VcRedist" "$($vc.repository)/archive/v$($vc.version).zip" Get-VcList
  }
  try {
    Install-PhpFromCache $Context
  } catch {
    Write-Verbose "Falling back to Install-Php: $_"
    Install-Php -Version $Context.Version -Architecture $Context.Architecture -ThreadSafe $Context.ThreadSafe -InstallVC -Path $Context.PhpDir -TimeZone UTC -InitialPhpIni production -Force
  }
}
