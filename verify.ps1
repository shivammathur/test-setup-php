param([string]$Arch,[string]$Mode,[int]$Sample)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$ts = $Mode -eq 'ts'
$order = if ($Sample % 2) { 'candidate', 'baseline' } else { 'baseline', 'candidate' }
$results = @{}
foreach ($variant in $order) {
  $dir = Join-Path $env:RUNNER_TEMP "PHP $variant"
  $null = New-Item -Type Directory -Path $dir
  $clock = [Diagnostics.Stopwatch]::StartNew()
  & "$PSScriptRoot\$variant.ps1" -Architecture $Arch -ThreadSafe $ts -Path $dir -Version '8.7'
  $clock.Stop()
  Write-Host "ELAPSED $variant $($clock.ElapsedMilliseconds)"
  if (Test-Path "$dir\master.zip") { throw 'Left a temporary archive' }
  $results[$variant] = $dir
}
foreach ($variant in $order) {
  $dir = $results[$variant]
  $cli = "$dir\php.exe"
  $build = & $cli -n -r 'echo PHP_VERSION, chr(32), PHP_INT_SIZE * 8, chr(32), (int)PHP_ZTS;'
  $bits = if ($Arch -eq 'x64') { 64 } else { 32 }
  if ($build -ne "8.7.0-dev $bits $([int]$ts)") {throw "PHP build mismatch $build"}
  $config = & $cli --ini
  if ($LASTEXITCODE -or !($config -like "*$dir\php.ini*")) {throw "Wrong ini $config"}
  foreach ($extension in 'xdebug','pcov') {
    $directive = if ($extension -eq 'xdebug') { 'zend_extension' } else { 'extension' }
    $value = & $cli -n -d "$directive=$dir\ext\php_$extension.dll" -r "echo phpversion('$extension');"
    if ($LASTEXITCODE -or !$value -or $value -notmatch '^\d+\.') {throw "Failed to load $extension $value"}
    Write-Host "LOADED $variant $extension $value"
  }
  foreach ($file in 'COMMIT','php.ini','ext\php_oci8.dll','ext\php_xdebug.dll','ext\php_pcov.dll') {
    if (!(Test-Path "$dir\$file" -PathType Leaf)) {throw "Missing $file"}
  }
  $files = @{}
  foreach ($file in Get-ChildItem -LiteralPath $dir -File -Recurse) {
    $rel = $file.FullName.Substring($dir.Length)
    if ($rel -eq '\php.ini') {
      $files[$rel] = [IO.File]::ReadAllText($file.FullName).Replace($dir,'<root>')
    } else {
      $files[$rel] = (Get-FileHash -LiteralPath $file.FullName).Hash
    }
  }
  if (!$reference) { $reference = $files } else {
    if ($files.Count -ne $reference.Count) {throw 'File count mismatch'}
    foreach ($key in $files.Keys) {
      if ($files[$key] -cne $reference[$key]) { throw "File mismatch $key" }
    }
  }
  Write-Host "VERIFIED $variant $build $(Get-Content "$dir\COMMIT") $($files.Count) files"
}
