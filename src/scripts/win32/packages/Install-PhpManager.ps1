Function Install-PhpManager($Context) {
  $downloads = $Context.Downloads
  if ($downloads.Manifest) {
    try {
      $Context.Manifest = $downloads.Manifest.GetAwaiter().GetResult() | ConvertFrom-Json
      Start-PhpArchive $Context
    } catch {
      Write-Verbose "Could not prefetch the PHP archive: $_"
      $Context.Manifest = $null
    }
  }
  Install-PSPackage PhpManager PhpManager\PhpManager $Context.Config.phpManager Get-Php -Download $downloads.PhpManager
}
