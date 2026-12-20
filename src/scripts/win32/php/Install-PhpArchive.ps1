# Extract once on the destination volume. Probe php.exe before replacing
# files, and merge the tree to preserve cached extensions and PhpManager.
Function Install-PhpArchive($Context, [string] $Archive, [string] $Release) {
  $php_dir = $Context.PhpDir
  $stage = Join-Path $php_dir ([IO.Path]::GetRandomFileName())
  try {
    [IO.Compression.ZipFile]::ExtractToDirectory($Archive, $stage)
    $actual = & "$stage\php.exe" -n -r 'echo PHP_VERSION, " x", PHP_INT_SIZE * 8, " ", (int) PHP_ZTS;'
    if ($LASTEXITCODE -ne 0 -or $actual -isnot [string] -or $actual -ne "$Release $($Context.Architecture) $([int]$Context.ThreadSafe)") {
      throw "Could not run PHP $Release with the requested architecture and thread safety"
    }
    foreach ($directory in [IO.Directory]::EnumerateDirectories($stage, '*', 'AllDirectories')) {
      [void][IO.Directory]::CreateDirectory($php_dir + $directory.Substring($stage.Length))
    }
    foreach ($file in [IO.Directory]::EnumerateFiles($stage, '*', 'AllDirectories')) {
      [IO.File]::Move($file, $php_dir + $file.Substring($stage.Length), $true)
    }
  } finally {
    if ([IO.Directory]::Exists($stage)) { [IO.Directory]::Delete($stage, $true) }
  }
}
