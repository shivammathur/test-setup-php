# Inspect just the requested DLL. Some builds suffix the filename with a version.
Function Get-LocalExtension {
  param([Parameter(Mandatory)][ValidatePattern('^[a-z0-9_][a-z0-9_-]*$')][string] $Extension)

  $file = Join-Path $ext_dir "php_$Extension.dll"
  if ([IO.File]::Exists($file)) {
    $files = @($file)
  } else {
    $files = [IO.Directory]::EnumerateFiles($ext_dir, "php_$Extension*.dll")
  }

  foreach ($path in $files) {
    try {
      $info = Get-PhpExtension -Path $path -ErrorAction Stop
    } catch {
      Write-Verbose "Cannot inspect ${path}: $_"
      continue
    }
    if ($info.Handle -ne $Extension -and $info.Name -ne $Extension) { continue }
    if ($info.Architecture -ne $installed.Architecture) { continue }
    if ($info.ApiVersion -and $info.ApiVersion -ne $installed.ApiVersion) { continue }
    if ($null -ne $info.ThreadSafe -and $info.ThreadSafe -ne $installed.ThreadSafe) { continue }
    return $info
  }
}
