# Use the same PHP build and verify every approach loads the same modules.
$requested = ($env:INPUT_EXTENSIONS -split ', ') | Where-Object { $_ -ne 'opcache' }
$path = "$php_dir\php.ini"
$before = [IO.File]::ReadAllBytes($path)
$base = [IO.File]::ReadAllLines($path) | Where-Object { $_ -notmatch '^(curl.cainfo|openssl.cafile|extension|zend_extension)=' }
$shipped = $enable_extensions | Where-Object { Test-Path "$ext_dir\php_$_.dll" }
$timer = [Diagnostics.Stopwatch]::StartNew()
function Lap([string]$label) {
  Write-Host "TIMING $label $($timer.ElapsedMilliseconds)"
  $timer.Restart()
}
try {
  [IO.File]::WriteAllLines($path,[string[]]$base)
  $timer.Restart()
  $bundle = Save-PhpCAInfo
  Add-Content $path "curl.cainfo=$bundle","openssl.cafile=$bundle"
  Lap fast-ca
  $bundled_extensions = Get-BundledExtensions
  if (!(Enable-BundledExtensions $enable_extensions)) { throw 'Unable to enable defaults' }
  Lap fast-defaults
  foreach ($name in $requested) { if (!(Enable-BundledExtensions $name)) {throw $name} }
  Lap fast-requested
  $expected = & "$php_dir\php.exe" -m
  $expectedBundle = (Get-FileHash $bundle).Hash
  [IO.File]::WriteAllLines($path,[string[]]$base)
  Remove-Item $bundle
  $timer.Restart()
  Enable-PhpExtension -Path $php_dir -Extension $shipped
  Lap manager-defaults
  Update-PhpCAInfo -Path $php_dir -Source Curl
  Lap manager-ca
  Enable-PhpExtension -Path $php_dir -Extension $requested
  Lap manager-requested
  $actual = & "$php_dir\php.exe" -m
  if ((Get-FileHash $bundle).Hash -ne $expectedBundle -or (Compare-Object $actual $expected)) { throw 'Output mismatch' }
  [IO.File]::WriteAllLines($path,[string[]]$base)
  $timer.Restart()
  Enable-PhpExtension -Path $php_dir -Extension ($shipped + $requested)
  Lap manager-combined
  $actual = & "$php_dir\php.exe" -m
  if (Compare-Object $actual $expected) { throw 'Batch mismatch' }
} finally {
  [IO.File]::WriteAllBytes($path,$before)
}
