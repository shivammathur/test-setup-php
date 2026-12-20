# Use PHP's own module name and the DLL's type. No extension inventory is needed.
Function Enable-LocalExtension {
  param([Parameter(Mandatory)][string[]] $Extension, $Info, [switch] $IfAvailable)

  $missing = @()
  $modules = @(foreach ($name in $Extension) {
    $module = if ($Info) { $Info } else { Get-LocalExtension $name }
    if ($module) {
      $module
    } elseif (!$IfAvailable) {
      $missing += $name
    }
  })
  if (!$modules -and !$missing) { return }

  # Modules without a DLL may already be compiled into the selected PHP.
  $names = $missing
  if ($modules) { $names += $modules.Name }
  $loaded = @(Get-LoadedExtension $names)
  foreach ($name in $missing) {
    if ($name -notin $loaded) { throw "No compatible DLL for $name" }
  }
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
