# Function to add debug symbols to PHP.
Function Add-DebugSymbols($Context) {
  $php_dir = $Context.PhpDir
  $stability = if ($Context.Nightly) { 'dev' } else { 'stable' }
  $asset = Get-PhpReleaseAsset -Context $Context -Type debug -Stability $stability
  $url = "$($Context.Builder)/releases/download/php$($Context.Version)/$asset"
  Get-File -Url $url -FallbackUrl "$($Context.Config.phpWindows)/releases/archives/$asset" -OutFile "$php_dir\$asset"
  Expand-Archive -Path $php_dir\$asset -DestinationPath $php_dir -Force
  Get-ChildItem -Path $php_dir -Filter php_*.pdb | Move-Item -Destination $Context.ExtDir
}
