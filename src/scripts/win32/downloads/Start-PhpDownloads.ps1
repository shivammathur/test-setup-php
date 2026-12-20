Function Start-PhpDownloads($Context, [string[]] $ToolUrls) {
  if ($Context.Architecture -ne 'x64' -or $Context.ThreadSafe -or $Context.Debug -or
      $Context.Version -eq 'pre' -or $Context.Nightly -or
      [version]$Context.Version -lt [version]$Context.Config.minimumDirectInstall) { return }

  $client = [Net.Http.HttpClient]::new()
  $Context.Downloads = @{
    Client = $client
    Tools = [hashtable]::new([StringComparer]::Ordinal)
  }
  $requests = $Context.Downloads
  $client.DefaultRequestHeaders.UserAgent.ParseAdd($tool_user_agent)
  $client.Timeout = [TimeSpan]::FromSeconds($Context.Config.prefetchTimeoutSeconds)
  if (!(Test-Path -LiteralPath "$($Context.BinDir)\PhpManager\PhpManager.psm1" -PathType Leaf)) {
    $requests.PhpManager = $client.GetByteArrayAsync($Context.Config.phpManager)
  }
  foreach ($url in $ToolUrls) {
    if (!$requests.Tools.ContainsKey($url)) { $requests.Tools[$url] = $client.GetByteArrayAsync($url) }
  }

  # File metadata is only a prefetch hint. Probe the executable before choosing a build.
  $current = (Get-Item "$($Context.PhpDir)\php.exe" -ErrorAction SilentlyContinue).VersionInfo
  if ("$($current.FileMajorPart).$($current.FileMinorPart)" -eq $Context.Version) {
    if (!$Context.Update) { return }
    $requests.CurrentVersion = "$($Context.Version).$($current.FileBuildPart)"
    $requests.Releases = $client.GetStringAsync("$($Context.Config.phpWindows)/releases/releases.json")
  }
  $requests.Manifest = $client.GetStringAsync("$($Context.Builder)/releases/download/php$($Context.Version)/manifest.json")
}
