$ErrorActionPreference = 'Stop'
Remove-Item Env:ImageOS,Env:ImageVersion -ErrorAction SilentlyContinue
$env:RUNNER_ENVIRONMENT = 'self-hosted'
$env:RUNNER = 'self-hosted'
$env:fail_fast = 'true'
$env:PATH = (($env:PATH.Split(';') | Where-Object { $_ -and $_ -notlike 'C:\tools\php*' }) -join ';') + ';'
. ./src/scripts/win32/New-PhpContext.ps1
. ./src/scripts/win32/environment/Initialize-Runner.ps1
foreach ($version in '5.5','8.4') {
    $env:RUNNER = if ($version -eq '5.5') { 'self-hosted' } else { 'github' }
    try {
        Initialize-Runner (New-PhpContext ./src $version production)
        throw 'Expected refusal'
    } catch {
        $expected = if ($version -eq '5.5') { '5.5 is not supported' } else { 'Runner set as github' }
        if ($_.Exception.Message -notlike "*$expected*") { throw }
    }
}
$env:RUNNER = 'self-hosted'
$env:update = 'false'
. ./src/scripts/win32.ps1 '5.6' production
if ($installed.MajorMinorVersion -ne '5.6' -or $php_dir -ne 'C:\tools\php5.6') { throw 'Minimum supported self-hosted PHP failed' }
$original = (Get-FileHash "$php_dir\php.exe").Hash
. ./src/scripts/win32.ps1 '8.4' production
Add-Extension gd
. ./src/scripts/win32.ps1 '8.4' production
if ($plan -ne 'Reuse' -or $context.Downloads -or $php_dir -ne 'C:\tools\php8.4') { throw 'Self-hosted reuse failed' }
if ((Get-FileHash C:\tools\php5.6\php.exe).Hash -ne $original) { throw 'Overwrote another PHP series' }
if (!(Get-LoadedExtension gd)) { throw 'Lost enabled extension' }
if (@(Select-String -Path $PROFILE -SimpleMatch 'setup-php.ps1').Count -ne 1) { throw 'Incorrect profile registration' }
if ([Environment]::GetEnvironmentVariable('PHPROOT','User') -ne $php_dir) { throw 'Wrong PHPROOT' }
