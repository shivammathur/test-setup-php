Function Add-Printf($Context) {
  $config = $Context.Config.printf
  $target = Join-Path $Context.BinDir 'printf.exe'
  foreach ($candidate in $config.paths) {
    $path = [Environment]::ExpandEnvironmentVariables($candidate)
    if ([IO.File]::Exists($path)) {
      New-Item -Path $target -ItemType SymbolicLink -Value $path -Force >$null
      return
    }
  }
  $archive = Join-Path $Context.BinDir 'printf.zip'
  Get-File -Url $config.url -OutFile $archive
  Expand-Archive -Path $archive -DestinationPath $Context.BinDir -Force
}
