Function Stop-PhpDownloads($Context) {
  if ($Context.Downloads) {
    $Context.Downloads.Client.Dispose()
    $Context.Downloads = $null
  }
}
