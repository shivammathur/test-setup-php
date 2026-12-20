# Use the same certificate source and checksum policy as the installed PhpManager.
Function Start-PhpCAInfo($Context) {
  $downloads = $Context.Downloads
  if (!$downloads) { return }
  try {
    $source = & (Get-Module PhpManager) {
      @{
        Url = $script:CACERT_PEM_URL
        Checksum = $script:CACERT_CHECKSUM_URL
        Algorithm = $script:CACERT_CHECKSUM_ALGORITHM
      }
    }
    if (!$source.Url -or !$source.Checksum -or !$source.Algorithm) { return }
    $downloads.CA = @{
      Bundle = $downloads.Client.GetByteArrayAsync($source.Url)
      Checksum = $downloads.Client.GetStringAsync($source.Checksum)
      Algorithm = $source.Algorithm
    }
  } catch {
    Write-Verbose "Could not prefetch CA certificates: $_"
  }
}
