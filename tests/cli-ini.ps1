$ErrorActionPreference = 'Stop'
$env:fail_fast = 'true'
$env:update = 'false'
$base = 'C:\tools\php'
$custom = (New-Item -ItemType Directory -Path "$env:RUNNER_TEMP\custom-ext").FullName
$cli = Join-Path $base 'php-cli.ini'
Copy-Item "$base\ext\php_xdebug.dll" "$custom\xdebug.dll"
Copy-Item "$base\ext\php_gd.dll" "$custom\php_gd.dll"
Set-Content $cli "extension_dir=$custom"
$env:PHPRC = $base
. ./src/scripts/win32.ps1 '8.4' production
if ($plan -ne 'Reuse' -or $installed.IniPath -ne $cli -or $ext_dir -ne $custom) { throw "Wrong configuration $plan $($installed.IniPath) $ext_dir" }
$baseHash = (Get-FileHash "$base\php.ini").Hash
$global:lookups = [Collections.Generic.List[string]]::new()
function Get-PhpExtension {
  [CmdletBinding()]param([string]$Path)
  $global:lookups.Add($Path)
  if (![IO.File]::Exists($Path)) { throw 'Unexpected extension inventory' }
  PhpManager\Get-PhpExtension -Path $Path
}
function Install-PhpExtension { throw 'Unexpected extension download' }
Add-ExtensionBatch gd,xdebug
$v = Get-LoadedExtensionVersion xdebug
if (!$v) { throw 'Missing Xdebug' }
$before = $lookups.Count
Add-Extension xdebug stable $v
Add-ExtensionBatch gd,xdebug
if ($before -ne 2 -or $lookups.Count -ne $before) { throw "Unexpected DLL lookup $lookups" }
if ((Get-FileHash "$base\php.ini").Hash -ne $baseHash) { throw 'Modified the inactive INI' }
if (!(Select-String -LiteralPath $cli -SimpleMatch "zend_extension=$custom\xdebug.dll" -Quiet)) { throw 'Missing CLI configuration' }
Write-Host "Custom INI verified with $lookups and active Xdebug $v"
