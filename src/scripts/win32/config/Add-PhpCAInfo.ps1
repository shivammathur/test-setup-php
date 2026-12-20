Function Add-PhpCAInfo($Context) {
  $ca = $Context.Downloads.CA
  if ($ca) {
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
      $iniPath = Join-Path $Context.PhpDir 'php.ini'
      Set-PhpIniKey -Key curl.cainfo -Value $path -Path $iniPath -ErrorAction Stop
      Set-PhpIniKey -Key openssl.cafile -Value $path -Path $iniPath -ErrorAction Stop
      return
    } catch {
      Write-Verbose "Retrying CA setup with PhpManager: $_"
    }
  }

  try {
    Update-PhpCAInfo -Path $Context.PhpDir -Source Curl
  } catch {
    Add-Log $cross PHP "Could not fetch CA certificate bundle from Curl"
    Update-PhpCAInfo -Path $Context.PhpDir -Source CurrentUser
  }
}
