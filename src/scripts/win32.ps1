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
. "$PSScriptRoot\win32.generated.ps1"
. "$PSScriptRoot\tools\add_tools.ps1"
. "$PSScriptRoot\extensions\add_extensions.ps1"
$context = New-PhpContext -Source $src -Version $version -Ini $ini

# run.ps1 dot-sources this entry point. Its tool and extension scripts share these variables.
$tick, $cross = [char]8730, [char]10007
$php_dir, $ext_dir, $bin_dir = $context.PhpDir, $context.ExtDir, $context.BinDir
$current_profile = $context.Profile
$arch, $ts = $context.Architecture, $context.ThreadSafe
$php_builder, $php_windows = $context.Builder, $context.Config.phpWindows
$github = ([uri]$php_builder).GetLeftPart([UriPartial]::Authority)

try {
  Start-PhpDownloads $context $ToolUrls
  Initialize-Runner $context
  Add-Printf >$null 2>&1

  Step-Log 'Setup PhpManager'
  Install-PhpManager $context >$null 2>&1
  Add-Log $tick 'PhpManager' 'Installed'

  Step-Log 'Setup PHP'
  $installed = Get-InstalledPhp $context
  $plan = Resolve-PhpInstallation $context $installed
  $version, $arch = $context.Version, $context.Architecture
  $nightly_versions = if ($context.Nightly) { '^' + [regex]::Escape($version) + '$' } else { '(?!)' }
  $status = 'Installed'
  $extra_version = ''
  switch ($plan) {
    'Install' { Install-PhpBuild $context >$null 2>&1 }
    'Nightly' { $extra_version = Install-PhpNightly $context }
    'Update'  { Update-Php $php_dir >$null 2>&1; $status = 'Updated to' }
    'Reuse'   { $status = 'Found' }
  }

  Add-PhpConfig $context
  if ($context.Debug) { Add-DebugSymbols $context }
  $installed = Test-PhpInstallation $context
  Initialize-PhpExtensions $context
  Add-PhpCAInfo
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
