# An upgrade may leave a stale DLL alongside the current build's versioned DLL.
Function Get-LocalExtension {
  param([Parameter(Mandatory)][ValidatePattern('^[a-z0-9_][a-z0-9_-]*$')][string] $Extension)

  $file = Join-Path $ext_dir "php_$Extension.dll"
  if ([IO.File]::Exists($file)) {
    $info = Get-ExtensionInfo $file $Extension
    if ($info) { return $info }
  }
  foreach ($path in [IO.Directory]::EnumerateFiles($ext_dir, "php_$Extension*.dll")) {
    if ([IO.Path]::GetFileNameWithoutExtension($path) -notmatch "^php_${Extension}[-_]?\d") { continue }
    $info = Get-ExtensionInfo $path $Extension
    if ($info) { return $info }
  }
}
