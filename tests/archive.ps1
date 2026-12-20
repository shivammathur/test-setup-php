$ErrorActionPreference = 'Stop'
Remove-Item Env:ImageOS,Env:ImageVersion,Env:RUNNER -ErrorAction SilentlyContinue
$env:RUNNER_ENVIRONMENT = 'self-hosted'
$env:PATH = (($env:PATH.Split(';') | Where-Object { $_ -and $_ -notlike 'C:\tools\php*' }) -join ';') + ';'
$env:fail_fast = 'true'
$global:installers = [Collections.Generic.HashSet[string]]::new()
# Ignore dot-sourced definitions and record each installer once across
# PowerShell's begin, process and end blocks.
$bp = Set-PSBreakpoint -Command Install-PhpArchive,Install-Php,Install-PhpFromUrl -Action {
  $cmd = (Get-PSCallStack)[1].Command
  if ($cmd -in 'Install-PhpArchive','Install-Php','Install-PhpFromUrl') { [void]$global:installers.Add($cmd) }
}
. ./src/scripts/win32.ps1 '8.4' production
if ($context.Downloads) { throw 'HTTP client was not released' }
Write-Host "Installers on direct path $($installers -join ', ')"
if (!$installers.SetEquals([string[]]@('Install-PhpArchive'))) { throw 'Unexpected installer on direct path' }
if ($php_dir -ne 'C:\tools\php8.4' -or $bin_dir -ne 'C:\tools\bin') { throw 'Unexpected directories' }
if ((Get-Command Get-Php).ModuleName -ne 'PhpManager') { throw 'PhpManager unavailable' }
$php = Get-Php -Path $php_dir
if ($php.MajorMinorVersion -ne '8.4' -or $php.ThreadSafe -or $php.Architecture -ne 'x64') { throw 'Wrong PHP build' }
& "$php_dir\php.exe" -m
& "$php_dir\php.exe" -r 'if (!extension_loaded("openssl") || !extension_loaded("mbstring") || !extension_loaded("curl") || !is_file(ini_get("curl.cainfo"))) exit(1);'
if ($LASTEXITCODE) { throw 'PhpManager configuration missing' }
$asset = Get-PhpReleaseAsset -Context $context -Type php
$bytes = [IO.File]::ReadAllBytes("$php_dir\$asset")
$context.Downloads = @{ Archive = [Threading.Tasks.Task]::FromResult($bytes) }
$php_dir = (New-Item -Path "$env:RUNNER_TEMP\fallback" -Type Directory).FullName
$ext_dir = "$php_dir\ext"
$context.PhpDir = $php_dir
$context.ExtDir = $ext_dir
$installers.Clear()
$originalProbe = (Get-Command Install-PhpArchive).ScriptBlock
function Install-PhpArchive($Context, $Archive, $Release) {
  try {
    & $originalProbe $Context $Archive '0.0.0'
  } catch {
    $global:rejected = $_.Exception.Message
    throw
  }
}
Install-PhpFromCache $context
Remove-PSBreakpoint -Breakpoint $bp
Write-Host "Deliberate failure $rejected"
Write-Host "Installers on fallback path $($installers -join ', ')"
if ($rejected -notlike 'Could not run PHP 0.0.0*' -or !$installers.Contains('Install-PhpFromUrl')) { throw 'PhpManager fallback missing' }
$second = Get-Php -Path $php_dir
if ($php.FullVersion -ne $second.FullVersion) { throw 'Fallback version mismatch' }
foreach ($file in 'php.exe','php8.dll',$asset) {
  if ((Get-FileHash "$php_dir\$file").Hash -ne (Get-FileHash "C:\tools\php8.4\$file").Hash) { throw "File mismatch $file" }
}
Write-Host "Direct and fallback PHP $($php.FullVersion) verified"
