param (
  [Parameter(Position = 0, Mandatory)]
  [ValidateNotNullOrEmpty()]
  [string] $version,
  [Parameter(Position = 1, Mandatory)]
  [ValidateNotNullOrEmpty()]
  [string] $ini,
  [string[]] $ToolUrls
)

$ProgressPreference = 'SilentlyContinue'
$setup_php_trace = 0
if ($env:SETUP_PHP_TRACE -match '^[12]$') {
  $setup_php_trace = [int]$env:SETUP_PHP_TRACE
  Set-PSDebug -Trace $setup_php_trace
}

$src = Join-Path $PSScriptRoot '..'
$loaderTimer = [Diagnostics.Stopwatch]::StartNew()
if ($env:CMDLET_LOADER -eq 'individual') {
    foreach ($cmdlet in [IO.Directory]::EnumerateFiles("$PSScriptRoot/win32", '*.ps1', 'AllDirectories')) {
        . $cmdlet
    }
} else {
    . "$PSScriptRoot\win32.generated.ps1"
}
$loaderTimer.Stop()
Write-Host "LOADER $env:CMDLET_LOADER $($loaderTimer.Elapsed.Ticks)"
. "$PSScriptRoot\tools\add_tools.ps1"
. "$PSScriptRoot\extensions\add_extensions.ps1"
$context = New-PhpContext -Source $src -Version $version -Ini $ini

# run.ps1 dot-sources this entry point. Its tool and extension scripts share these variables.
$tick, $cross = [char]8730, [char]10007
$php_dir, $ext_dir, $bin_dir = $context.PhpDir, $context.ExtDir, $context.BinDir
$current_profile = $context.Profile
$arch, $ts = $context.Architecture, $context.ThreadSafe
$php_windows = $context.Config.phpWindows
$github = ([uri]$context.Builder).GetLeftPart([UriPartial]::Authority)

try {
  Start-PhpDownloads $context $ToolUrls
  Initialize-Runner $context
  Add-Printf $context >$null 2>&1

  Step-Log 'Setup PhpManager'
  Install-PhpManager $context >$null 2>&1
  Start-PhpCAInfo $context
  Add-Log $tick 'PhpManager' 'Installed'

  Step-Log 'Setup PHP'
  $installed = Get-InstalledPhp $context
  $plan = Resolve-PhpInstallation $context $installed
  $version, $arch = $context.Version, $context.Architecture
  $status = 'Installed'
  $extra_version = ''
  switch ($plan) {
    'Install' { Install-PhpBuild $context >$null 2>&1 }
    'Nightly' { $extra_version = Install-PhpNightly $context }
    'Update'  { Update-PhpBuild $context $installed >$null 2>&1; $status = 'Updated to' }
    'Reuse'   { $status = 'Found' }
  }

  $caPath = Receive-PhpCAInfo $context
  Add-PhpConfig $context -CAPath $caPath
  if ($context.Debug) { Add-DebugSymbols $context }
  $installed = Test-PhpInstallation $context
  # PhpManager resolves the active CLI configuration, including PHPRC.
  if ($installed.ExtensionsPath) { $ext_dir = $context.ExtDir = $installed.ExtensionsPath }
  Initialize-PhpExtensions $context
  if (!$caPath) { Add-PhpCAInfo }
  Add-OpenSSLConf
  if ($context.Downloads) {
    foreach ($request in $context.Downloads.Tools.GetEnumerator()) {
      Receive-ToolDownload $request.Key $request.Value
    }
  }
} finally {
  Stop-PhpDownloads $context
}

Copy-Item -Path $src\configs\pm\*.json -Destination $env:RUNNER_TOOL_CACHE
Set-Output php-version $installed.FullVersion
Add-Log $tick 'PHP' "$status PHP $($installed.FullVersion)$extra_version"
