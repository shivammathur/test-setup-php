# Inspect only the properties needed to select or validate a build. Never load
# another build's php.ini or extensions during this probe.
Function Get-PhpBuildInfo([string] $Path) {
  $probe = 'echo PHP_VERSION, " x", PHP_INT_SIZE * 8, " ", (int) PHP_ZTS;'
  $result = & "$Path\php.exe" -n -r $probe 2>$null
  if ($LASTEXITCODE -ne 0 -or $result -isnot [string] -or
      $result -notmatch '^(?<full>(?<series>\d+\.\d+)\.\d+) (?<arch>x\d+) (?<zts>[01])$') { return }

  return @{
    FullVersion = $Matches.full
    MajorMinorVersion = $Matches.series
    Architecture = $Matches.arch
    ThreadSafe = [bool][int]$Matches.zts
  }
}
