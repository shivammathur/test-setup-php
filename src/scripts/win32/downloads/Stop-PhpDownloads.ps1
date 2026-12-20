Function Stop-PhpDownloads($Context) {
  if ($Context.Downloads) {
    try {
      if ($Context.Downloads.Archive) { Close-PhpArchive $Context.Downloads.Archive }
    } finally {
      $Context.Downloads.Client.Dispose()
      $Context.Downloads = $null
    }
  }
}
