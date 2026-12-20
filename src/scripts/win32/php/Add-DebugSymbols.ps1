# Function to add debug symbols to PHP.
Function Add-DebugSymbols($Context) {
  $php_dir = $Context.PhpDir
  $stability = if ($Context.Nightly) { 'dev' } else { 'stable' }
  $asset = Get-PhpReleaseAsset -Context $Context -Type debug -Stability $stability
  Get-File -Url $php_builder/releases/download/php$version/$asset -FallbackUrl $php_windows/releases/archives/$asset -OutFile $php_dir\$asset
  Expand-Archive -Path $php_dir\$asset -DestinationPath $php_dir -Force
  Get-ChildItem -Path $php_dir -Filter php_*.pdb | Move-Item -Destination $ext_dir
}
