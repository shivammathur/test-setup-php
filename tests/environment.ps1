$ErrorActionPreference = 'Stop'
. ./src/scripts/win32.ps1 '8.4' production
# A rejected CA download must leave the live file intact.
$file = Join-Path $php_dir $context.Config.caFile
$original = (Get-FileHash $file).Hash
$context.Downloads = @{ CA = @{
    Bundle = [Threading.Tasks.Task]::FromResult([byte[]](1,2,3))
    Checksum = [Threading.Tasks.Task]::FromResult('wrong')
    Algorithm = 'SHA256'
} }
if ((Receive-PhpCAInfo $context) -or (Get-FileHash $file).Hash -ne $original) { throw 'Invalid certificate bundle accepted' }
Add-PhpCAInfo
php -r 'if (!is_file(ini_get("curl.cainfo")) || !is_file(ini_get("openssl.cafile"))) exit(1);'
if ($LASTEXITCODE) { throw 'CA fallback failed' }

# Exercise local PowerShell outside the Actions command-file environment.
Remove-Item Env:GITHUB_ENV,Env:GITHUB_PATH,Env:GITHUB_OUTPUT -ErrorAction SilentlyContinue
$current_profile = New-TemporaryFile
$testDir = Join-Path $env:TEMP 'local tools'
$userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
try {
    Add-Path -PathItem $testDir -Force
    Add-Path -PathItem $testDir
    Add-Env -EnvName SETUP_PHP_FIXTURE -EnvValue ready
    if ((Get-PathFromRegistry).Split(';')[0] -ne $testDir) { throw 'Registry path missing' }
    if ([Environment]::GetEnvironmentVariable('SETUP_PHP_FIXTURE','User') -ne 'ready') { throw 'Registry export failed' }
    if (@(Select-String -Path $current_profile -Pattern 'function Get-PathFromRegistry' -SimpleMatch).Count -ne 1) {
        throw 'Local profile was not updated exactly once'
    }
} finally {
    [Environment]::SetEnvironmentVariable('Path',$userPath,'User')
    [Environment]::SetEnvironmentVariable('SETUP_PHP_FIXTURE',$null,'User')
    Remove-Item $current_profile
}
