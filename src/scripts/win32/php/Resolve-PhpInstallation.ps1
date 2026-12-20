Function Resolve-PhpInstallation($Context, $Installed) {
  if ($Context.Version -eq 'pre') {
    if (!$Installed) { throw 'No pre-installed PHP version found' }
    $Context.Version = $Installed.MajorMinorVersion
    $Context.Architecture = $Installed.Architecture
    $Context.Nightly = [version]$Context.Version -ge $Context.NightlyVersion
  }
  if (!$Installed -or $Installed.MajorMinorVersion -ne $Context.Version -or
      $Installed.ThreadSafe -ne $Context.ThreadSafe -or $Installed.Architecture -ne $Context.Architecture) {
    if ($Context.Nightly) { return 'Nightly' }
    return 'Install'
  }
  if ($Context.Update -or $Context.Debug -or $Context.ThreadSafe) { return 'Update' }
  return 'Reuse'
}
