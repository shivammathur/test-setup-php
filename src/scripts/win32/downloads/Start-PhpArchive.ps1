# Stream to a sibling file while PhpManager is loading. Publish only complete archives.
Function Start-PhpArchive($Context) {
  $asset = Get-PhpReleaseAsset -Context $Context -Type php
  $release = $Context.Manifest.stable.version
  if ($asset -notmatch '^php-(?<release>\d+\.\d+\.\d+)(?<nts>-nts)?-Win32-v[sc]\d+-(?<arch>x\d+)\.zip$' -or
      $Matches.release -ne $release -or !$release.StartsWith("$($Context.Version).") -or
      $Matches.arch -ne $Context.Architecture -or [bool]$Matches.nts -eq $Context.ThreadSafe) {
    throw 'Unexpected Windows PHP release'
  }
  $Context.Downloads.ArchiveRequested = $true
  $client = $Context.Downloads.Client
  $archive = @{
    Path = Join-Path $Context.PhpDir ([IO.Path]::GetRandomFileName())
    Timeout = [Threading.CancellationTokenSource]::new($client.Timeout)
  }
  try {
    $url = "$($Context.Builder)/releases/download/php$($Context.Version)/$asset"
    $archive.Input = $client.GetStreamAsync($url).GetAwaiter().GetResult()
    $archive.Output = [IO.File]::Create($archive.Path)
    $archive.Copy = $archive.Input.CopyToAsync($archive.Output, $archive.Timeout.Token)
    $Context.Downloads.Archive = $archive
  } catch {
    Close-PhpArchive $archive
    Write-Verbose "Archive prefetch failed: $_"
  }
}
