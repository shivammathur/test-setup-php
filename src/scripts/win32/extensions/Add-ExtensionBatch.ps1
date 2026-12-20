# Activate independent local extensions in one INI update. A missing module,
# a dependency or a failed load needs the usual ordered per-extension handling.
Function Add-ExtensionBatch([string[]] $Extension) {
  try {
    foreach ($name in $Extension) {
      if ([IO.File]::Exists("$env:TEMP\extdisabled\$name") -or
          [IO.Directory]::Exists("$ext_dir\$name-vc$($installed.VCVersion)-$arch")) {
        throw "Individual setup required for $name"
      }
    }
    Enable-LocalExtension -Extension ($Extension | Select-Object -Unique)
  } catch {
    Write-Verbose "Setting up extensions individually: $_"
    foreach ($name in $Extension) { Add-Extension $name }
    return
  }
  foreach ($name in $Extension) { Add-Log $tick $name 'Enabled' }
}
