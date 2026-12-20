# Use PHP's own module name and the DLL's type. No extension inventory is needed.
Function Enable-LocalExtension {
  param([Parameter(Mandatory)][string[]] $Extension, $Info, [switch] $IfAvailable)

  $modules = foreach ($name in $Extension) {
    $module = if ($Info) { $Info } else { Get-LocalExtension $name }
    if (!$module) {
      if ($IfAvailable -or (Get-LoadedExtension $name)) { continue }
      throw "No compatible DLL for $name"
    }
    $module
  }
  if (!$modules) { return }

  $loaded = @(Get-LoadedExtension $modules.Name)
  $pending = @($modules | Where-Object { $_.Name -notin $loaded })
  if (!$pending) { return }

  $path = Join-Path $php_dir 'php.ini'
  $original = [IO.File]::ReadAllBytes($path)
  $directives = foreach ($module in $pending) {
    $key = if ($module.Type -eq 'Zend') { 'zend_extension' } else { 'extension' }
    "$key=$($module.Filename)"
  }
  try {
    Add-Content -LiteralPath $path -Value (@('') + $directives) -ErrorAction Stop
    $active = @(Get-LoadedExtension $pending.Name)
    foreach ($module in $pending) {
      if ($module.Name -notin $active) { throw "PHP failed to load $($module.Filename)" }
    }
  } catch {
    [IO.File]::WriteAllBytes($path, $original)
    throw
  }
}
