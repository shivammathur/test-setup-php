# A previous build's php.ini can load DLLs for a different PHP version.
Function Get-InstalledPhp($Context) {
  if (!(Test-Path -LiteralPath "$($Context.PhpDir)\php.exe" -PathType Leaf)) { return }
  if ($Context.Downloads) {
    try {
      $build = Get-PhpBuildInfo $Context.PhpDir
      if ($build) { return $build }
    } catch {
      Write-Verbose "Falling back to PhpManager for build detection: $_"
    }
  }
  $path = Join-Path $Context.PhpDir 'php.ini'
  $backup = $null
  if ([IO.File]::Exists($path)) {
    $backup = Join-Path $Context.PhpDir ([IO.Path]::GetRandomFileName())
    [IO.File]::Move($path, $backup)
  }
  try {
    Get-Php -Path $Context.PhpDir -ErrorAction Stop 2>$null 3>$null
  } catch {
    Write-Verbose "Unable to probe the installed PHP build: $_"
  } finally {
    if ($backup) { [IO.File]::Move($backup, $path) }
  }
}
