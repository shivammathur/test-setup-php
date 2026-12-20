Function Initialize-PhpExtensions($Context) {
  $release = [version]$Context.Version
  $legacy = $Context.Config.legacyOpenSSL
  if ($release -lt [version]$legacy.before) {
    foreach ($file in $legacy.files) {
      Get-File -Url "$($Context.Builder)/releases/download/$($legacy.release)/$file" -OutFile "$($Context.PhpDir)\$file"
    }
  }

  $defaults = @($Context.Config.defaultExtensions)
  foreach ($entry in $Context.Config.sharedExtensions.PSObject.Properties) {
    if ($release -ge [version]$entry.Value.builtin) {
      # A former shared module can leave a stale DLL behind during an upgrade.
      $path = Join-Path $Context.ExtDir "php_$($entry.Name).dll"
      if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Force }
    } elseif ($release -ge [version]$entry.Value.from) {
      $defaults += $entry.Name
    }
  }
  $shared = @($defaults | Where-Object { Test-Path -LiteralPath "$($Context.ExtDir)\php_$_.dll" })
  if ($shared.Count) { Enable-LocalExtension -Extension $shared }
}
