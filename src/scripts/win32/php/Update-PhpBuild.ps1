# The official index decides whether an update is due. Only use the mirror
# when it offers that exact patch, otherwise let PhpManager resolve the build.
Function Update-PhpBuild($Context, $Installed) {
  $downloads = $Context.Downloads
  if ($downloads.Releases -and $Installed.FullVersion -match '^\d+\.\d+\.\d+$') {
    try {
      $releases = $downloads.Releases.GetAwaiter().GetResult() | ConvertFrom-Json -ErrorAction Stop
      $latest = $releases.($Context.Version).version
      if ($latest -notmatch '^\d+\.\d+\.\d+$' -or !$latest.StartsWith("$($Context.Version).")) {
        throw 'Missing or invalid PHP release version'
      }
      if ([version]$Installed.FullVersion -ge [version]$latest) { return }
      if ($Context.Manifest.stable.version -ne $latest) { throw 'PHP mirror is out of date' }
      Install-PhpFromCache $Context -Update
      return
    } catch {
      Write-Verbose "Falling back to Update-Php: $_"
    }
  }
  Update-Php -Path $Context.PhpDir
}
