$ErrorActionPreference = 'Stop'
$env:APPDATA = Join-Path $env:RUNNER_TEMP "Test User's Files\AppData\Roaming"
. ./action/src/scripts/tools/add_tools.ps1
# Keep the real profile writer and path handling without running PHP setup a second time.
$ast = [System.Management.Automation.Language.Parser]::ParseFile("$pwd/action/src/scripts/win32.ps1", [ref]$null, [ref]$null)
foreach ($func in $ast.FindAll({param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -in 'Add-Path','Add-ToProfile'}, $true)) { . ([scriptblock]::Create($func.Extent.Text)) }
function Add-ComposerToolHelper { }
function Enable-PhpExtension { }
function Add-Log { }
function Add-ToolsHelper { }
$composer_version = '2.11.3'
$current_profile = Join-Path $env:RUNNER_TEMP "fallback-launcher-profile.ps1"
New-Item -ItemType File $current_profile -Force | Out-Null
$url = 'https://github.com/phpstan/phpstan/releases/download/2.1.0/phpstan.phar'
$hash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($url))).Substring(0,16)
Set-Content (Join-Path $env:TEMP "phpstan-$hash") -Value '<?php echo $argv[1];'
Add-ComposerTool phpstan 'phpstan:2.1.0' 'phpstan/' scoped $url '-V'
$launcher = Join-Path $composer_bin '_tools/phpstan/phar/phpstan.bat'
if ((& $launcher 'two words') -cne 'two words' -or $LASTEXITCODE -ne 0) { throw 'Spaced PHAR launch failed' }
. $current_profile
if ((phpstan 'profile alias') -cne 'profile alias' -or $LASTEXITCODE -ne 0) { throw 'Fallback profile alias failed' }
# Exercise the full-path profile alias that Add-Tool generates for a regular launcher.
$current_profile = Join-Path $env:RUNNER_TEMP "absolute-launcher-profile.ps1"
New-Item -ItemType File $current_profile -Force | Out-Null
$bin_dir = Split-Path $launcher
Add-Tool $url phpstan '-V'
Remove-Item Alias:phpstan
. $current_profile
if ((phpstan 'absolute alias') -cne 'absolute alias' -or $LASTEXITCODE -ne 0) { throw 'Quoted profile path failed' }
Get-Content $launcher
