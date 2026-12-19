# Hosted x64 NTS builds. Overlap network requests with PhpManager setup.
Function Start-PhpDownloads {
  $client = [Net.Http.HttpClient]::new()
  $client.DefaultRequestHeaders.UserAgent.ParseAdd($tool_user_agent)
  $client.Timeout = [TimeSpan]::FromSeconds(15)
  $requests = @{
    Client = $client
    Bundle = $client.GetByteArrayAsync('https://curl.se/ca/cacert.pem')
    Checksum = $client.GetStringAsync('https://curl.se/ca/cacert.pem.sha256')
  }
  if ($ComposerUrl) {
    $requests.Composer = $client.GetByteArrayAsync($ComposerUrl)
  }
  if ($version -ne 'pre') {
    $requests.Manifest = $client.GetStringAsync("$php_builder/releases/download/php$version/manifest.json")
  }
  return $requests
}

# Keep the installed release if it is current. Check the upstream release
# index so that a lagging mirror cannot suppress a patch update.
Function Update-HostedPhp {
  if ($installed.FullVersion -notmatch '^\d+\.\d+\.\d+$' -or $installed.Architecture -ne 'x64') {
    throw 'Unsupported installed build'
  }
  $releases = Invoke-RestMethod "$php_windows/releases/releases.json" -TimeoutSec 5
  $latest = $releases.$version.version
  if ($latest -notmatch '^\d+\.\d+\.\d+$') { throw 'Missing release version' }
  if ([version]$installed.FullVersion -ge [version]$latest) { return }
  Install-PhpFromCache -UpdateVersion $latest
}

# Extract once on the destination volume. Probe php.exe before replacing
# files, and merge the tree to preserve cached extensions and PhpManager.
Function Install-HostedPhp([string] $Archive, [string] $Release) {
  $stage = Join-Path $php_dir ([IO.Path]::GetRandomFileName())
  try {
    [IO.Compression.ZipFile]::ExtractToDirectory($Archive, $stage)
    $actual = & "$stage\php.exe" -n -r 'echo PHP_VERSION, " ", PHP_INT_SIZE, " ", PHP_ZTS;'
    if ($LASTEXITCODE -ne 0 -or $actual -ne "$Release 8 0") {
      throw "Could not run PHP $Release NTS x64"
    }
    foreach ($directory in [IO.Directory]::EnumerateDirectories($stage, '*', 'AllDirectories')) {
      [void][IO.Directory]::CreateDirectory($php_dir + $directory.Substring($stage.Length))
    }
    foreach ($file in [IO.Directory]::EnumerateFiles($stage, '*', 'AllDirectories')) {
      [IO.File]::Move($file, $php_dir + $file.Substring($stage.Length), $true)
    }
  } finally {
    if ([IO.Directory]::Exists($stage)) { [IO.Directory]::Delete($stage, $true) }
  }
}

# Both downloads must succeed and match before replacing the CA bundle.
Function Save-PhpCAInfo {
  $bytes = $downloads.Bundle.GetAwaiter().GetResult()
  $checksum = $downloads.Checksum.GetAwaiter().GetResult()
  $actual = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes))
  if ($checksum -notmatch "^$actual(\s|$)") { throw 'CA bundle checksum mismatch' }
  $path = "$php_dir\ssl\cacert.pem"
  [void][IO.Directory]::CreateDirectory("$php_dir\ssl")
  [IO.File]::WriteAllBytes($path, $bytes)
  return $path
}
