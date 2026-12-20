param([string]$Timeout = '0', [switch]$Custom)
$ErrorActionPreference = 'Stop'
if ($env:COMPOSER_NO_INTERACTION -ne '1' -or $env:COMPOSER_NO_AUDIT -ne '1' -or
    $env:COMPOSER_PROCESS_TIMEOUT -ne $Timeout) { throw 'Composer environment not exported' }
$homeDir = "$env:APPDATA\Composer"
$auth = Get-Content "$homeDir\auth.json" -Raw | ConvertFrom-Json
if (!$env:EXPECTED_TOKEN -or $auth.'github-oauth'.'github.com' -cne $env:EXPECTED_TOKEN) {
    throw 'Incorrect GitHub authentication'
}
if ($Custom) {
    $basic = $auth.'http-basic'
    if ($basic.'repo.packagist.com'.username -ne 'token' -or $basic.'repo.packagist.com'.password -ne 'fixture' -or
        $basic.'example.invalid'.username -ne 'e2e' -or $basic.'example.invalid'.password -ne 'sample') {
        throw 'Failed to merge Composer authentication'
    }
    $plugins = (Get-Content "$homeDir\composer.json" -Raw | ConvertFrom-Json).config.'allow-plugins'
    foreach ($plugin in 'composer/installers','composer/satis') {
        if ($plugins.$plugin -ne $true) { throw "Plugin missing from allowlist $plugin" }
    }
}
if (!(Test-Path C:\tools\php\composer.phar)) { throw 'Composer PHAR missing' }
$result = composer --version --no-ansi
if ($LASTEXITCODE -or "$result" -notmatch 'Composer version 2\.') { throw "Unexpected Composer $result" }
Write-Host $result
