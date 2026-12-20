Function Close-PhpArchive($Archive) {
  $Archive.Timeout.Cancel()
  if ($Archive.Copy) {
    try { $Archive.Copy.GetAwaiter().GetResult() | Out-Null } catch { Write-Verbose "Archive copy stopped: $_" }
  }
  if ($Archive.Output) { $Archive.Output.Dispose() }
  if ($Archive.Input) { $Archive.Input.Dispose() }
  $Archive.Timeout.Dispose()
  [IO.File]::Delete($Archive.Path)
}
