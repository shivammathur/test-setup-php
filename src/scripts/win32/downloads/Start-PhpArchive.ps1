# Stream to a sibling file while PhpManager is loading. Publish only complete archives.
Function Start-PhpArchive($Context) {
  $asset = Get-PhpReleaseAsset -Context $Context -Type php
  $release = $Context.Manifest.stable.version
  if ($asset -notmatch '^php-(\d+\.\d+\.\d+)-nts-Win32-vs\d+-x64\.zip$' -or
      $Matches[1] -ne $release -or !$release.StartsWith("$($Context.Version).")) {
    throw 'Unexpected Windows PHP release'
  }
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
