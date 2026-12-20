# Return the INI path only after checking the downloaded bundle against its digest.
Function Receive-PhpCAInfo($Context) {
  $ca = $Context.Downloads.CA
  if (!$ca) { return }
  try {
    $bytes = $ca.Bundle.GetAwaiter().GetResult()
    $checksum = $ca.Checksum.GetAwaiter().GetResult()
    $stream = [IO.MemoryStream]::new($bytes, $false)
    try {
      $hash = Get-FileHash -InputStream $stream -Algorithm $ca.Algorithm -ErrorAction Stop
    } finally {
      $stream.Dispose()
    }
    if (!$bytes.Length -or ($checksum -split '\s+')[0] -ne $hash.Hash) {
      throw 'CA bundle checksum mismatch'
    }
    $path = Join-Path $Context.PhpDir $Context.Config.caFile
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($path))
    [IO.File]::WriteAllBytes($path, $bytes)
    return $path
  } catch {
    Write-Verbose "Retrying CA setup with PhpManager: $_"
  }
}
