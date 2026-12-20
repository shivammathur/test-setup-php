Function Receive-PhpArchive($Context, [string] $Asset, [string] $Path) {
  $archive = $Context.Downloads.Archive
  if ($archive) {
    try {
      $archive.Copy.GetAwaiter().GetResult() | Out-Null
      $archive.Output.Dispose()
      [IO.File]::Move($archive.Path, $Path, $true)
      return
    } catch {
      Write-Verbose "Retrying PHP download: $_"
    } finally {
      Close-PhpArchive $archive
      $Context.Downloads.Archive = $null
    }
  }
  $url = "$($Context.Builder)/releases/download/php$($Context.Version)/$Asset"
  Get-File -Url $url -FallbackUrl "$($Context.Config.phpWindows)/releases/archives/$Asset" -OutFile $Path
}
