$ErrorActionPreference = 'Stop'
$env:fail_fast = 'true'
. ./src/scripts/win32.ps1 '8.4' production
Add-Extension xdebug
$ver = php -r 'echo phpversion("xdebug");'
if (!$ver) { throw 'Missing xdebug' }
$cache = "$ext_dir\xdebug-$ver"
Copy-Item "$ext_dir\php_xdebug.dll" $cache
Disable-PhpExtension -Path $php_dir -Extension xdebug
Remove-Item "$ext_dir\php_xdebug.dll"
$global:probes = [Collections.Generic.List[string]]::new()
function Get-PhpExtension {
  [CmdletBinding()]param([string]$Path)
  $global:probes.Add($Path)
  if (![IO.File]::Exists($Path)) { throw 'Directory probe' }
  PhpManager\Get-PhpExtension -Path $Path
}
function Install-PhpExtension { throw 'Unexpected installation' }
$loadedProbe = (Get-Command Get-LoadedExtension).ScriptBlock
$global:queries = [Collections.Generic.List[string]]::new()
function Get-LoadedExtension([string[]]$Name, [switch]$NoIni) {
  $global:queries.Add(($Name -join ','))
  & $loadedProbe -Name $Name -NoIni:$NoIni
}
Add-ExtensionBatch xml,gd,gd
Write-Host "Activation queries: $($queries -join ' / ')"
if ($queries.Count -ne 2 -or $queries[0] -ne 'xml,gd' -or $queries[1] -ne 'gd') { throw 'Not a single activation batch' }
Add-Extension gd
Add-Extension xdebug stable $ver
Add-Extension xdebug
Write-Host "DLL probes: $($global:probes -join ', ')"
foreach ($probe in $global:probes) {
  if ($probe -notin "$ext_dir\php_gd.dll","$ext_dir\php_xdebug.dll") { throw "Unexpected probe $probe" }
}
if ((Get-FileHash $cache).Hash -ne (Get-FileHash "$ext_dir\php_xdebug.dll").Hash) { throw 'Cached DLL mismatch' }
php -v
php -r 'foreach (["gd","xml","xdebug"] as $name) if (!extension_loaded($name)) throw new Exception($name);'
if ($LASTEXITCODE) { throw 'Missing expected extension' }
foreach ($prefix in 'extension=.*php_gd','zend_extension=.*php_xdebug') {
  if (@(Select-String -LiteralPath "$php_dir\php.ini" -Pattern "^$prefix\.dll").Count -ne 1) { throw "Bad INI directive $prefix" }
}
