# Function to fetch a file from a URL.
Function Get-File {
  param (
    [string]$Url,
    [string]$FallbackUrl,
    [string]$OutFile = '',
    [int]$Retries = 3,
    [int]$TimeoutSec = 0,
    $Download
  )

  if ($Download) {
    try {
      [IO.File]::WriteAllBytes($OutFile, $Download.GetAwaiter().GetResult())
      return
    } catch {
      Write-Verbose "Prefetch failed, retrying $Url"
    }
  }

  for ($i = 0; $i -lt $Retries; $i++) {
    try {
      if($OutFile -ne '') {
        Invoke-WebRequest -Uri $Url -OutFile $OutFile -TimeoutSec $TimeoutSec
      } else {
        Invoke-WebRequest -Uri $Url -TimeoutSec $TimeoutSec
      }
      break;
    } catch {
      if ($i -eq ($Retries - 1)) {
        if($FallbackUrl) {
          try {
            if($OutFile -ne '') {
              Invoke-WebRequest -Uri $FallbackUrl -OutFile $OutFile -TimeoutSec $TimeoutSec
            } else {
              Invoke-WebRequest -Uri $FallbackUrl -TimeoutSec $TimeoutSec
            }
          } catch {
            throw "Failed to download the assets from $Url and $FallbackUrl"
          }
        } else {
          throw "Failed to download the assets from $Url"
        }
      }
    }
  }
}
