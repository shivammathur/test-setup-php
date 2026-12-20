param([string]$Group)
$ErrorActionPreference = 'Stop'
$env:update = 'false'
Set-Item Env:INPUT_PHP-VERSION '8.4'
Set-Item Env:INPUT_INI-FILE production
$env:INPUT_TOOLS = 'none'

# Capture the packaged action so unrelated failures cannot pass a negative case.
function Test-ActionResult([string]$Diagnostic, [switch]$Fails, [switch]$Strict) {
    Set-Item Env:FAIL-FAST $Strict.ToString().ToLowerInvariant()
    $watch = [Diagnostics.Stopwatch]::StartNew()
    $log = (node dist/index.js 2>&1 | Out-String) -replace '\x1b\[[0-9;]*m',''
    $exit = $LASTEXITCODE
    $watch.Stop()
    Write-Host "Timed process $($watch.Elapsed.TotalMilliseconds) ms"
    if (($exit -ne 0) -ne $Fails.IsPresent -or $log -notmatch $Diagnostic) {
        throw "Expected '$Diagnostic' with failure=$Fails, got exit $exit. Last output: $($log.Substring([Math]::Max(0,$log.Length-900)))"
    }
    Write-Host "Verified '$Diagnostic' with exit $exit"
    return $log
}

switch ($Group) {
    extensions {
        $env:INPUT_EXTENSIONS = 'gd, missing_e2e_extension, zip'
        $null = Test-ActionResult 'Could not install missing_e2e_extension'
        php ../tests/extensions.php gd,zip,:missing_e2e_extension
        if ($LASTEXITCODE) { throw 'Graceful extension handling failed' }
        $null = Test-ActionResult 'Could not install missing_e2e_extension' -Strict -Fails
        $env:INPUT_EXTENSIONS = ':xml'
        $null = Test-ActionResult 'Could not disable xml' -Strict -Fails
        $env:INPUT_EXTENSIONS = 'xdebug-3.5.3'
        $null = Test-ActionResult 'xdebug .*enabled' -Strict
        $file = 'C:\tools\php\ext\php_xdebug.dll'
        $before = (Get-FileHash $file).Hash
        Copy-Item C:\tools\php\ext\php_gd.dll C:\tools\php\ext\xdebug-99.0.0
        $env:INPUT_EXTENSIONS = 'xdebug-99.0.0'
        $null = Test-ActionResult 'Could not install xdebug' -Strict -Fails
        if ((Get-FileHash $file).Hash -ne $before) { throw 'Failed pin replaced working DLL' }
        php ../tests/extensions.php xdebug=3.5.3
        if ($LASTEXITCODE) { throw 'Failed pin broke PHP' }
    }
    tools {
        $env:INPUT_TOOLS = 'blackfire-player, phpunit'
        $null = Test-ActionResult 'not a windows tool'
        if (!(Test-Path C:\tools\php\phpunit.bat)) { throw 'Valid tool skipped' }
        $null = Test-ActionResult 'not a windows tool' -Strict -Fails
        $env:INPUT_TOOLS = 'composer:v2, prestissimo, composer-prefetcher'
        $text = Test-ActionResult 'Skipping prestissimo'
        if ($text -notmatch 'Skipping automatic-composer-prefetcher') { throw 'Composer v1 plugin not skipped' }
    }
    checksum {
        $digest = '0' * 64
        foreach ($pin in 'phpunit','phpunit:latest','phpunit:stable','phpunit:preview','phpunit:snapshot',
                         'phpunit:11','phpunit:11.x','phpunit:11.5','phpunit:11.5.x') {
            $env:INPUT_TOOLS = "$pin@sha256:$digest"
            $null = Test-ActionResult 'requires a full version' -Strict -Fails
        }
        foreach ($pin in 'symfony:5.0.0','composer/installers:2.3.0','behat:3.14.0') {
            $env:INPUT_TOOLS = "$pin@sha256:$digest"
            $null = Test-ActionResult 'Checksum verification is not supported' -Strict -Fails
        }
        $env:INPUT_TOOLS = "composer:2.11.4@sha256:$digest"
        $null = Test-ActionResult 'Checksum verification failed for composer' -Fails
        $env:INPUT_TOOLS = "phpunit:11.5.0@sha256:$digest"
        $null = Test-ActionResult 'Checksum verification failed for phpunit'
        if (Test-Path C:\tools\php\phpunit.bat) { throw 'Rejected tool was installed' }
        $null = Test-ActionResult 'Checksum verification failed for phpunit' -Strict -Fails
    }
    inputs {
        Set-Item Env:INPUT_PHP-VERSION 'bad-version'
        $null = Test-ActionResult 'Invalid PHP version' -Fails
        Remove-Item Env:INPUT_PHP-VERSION
        Set-Item Env:INPUT_PHP-VERSION-FILE 'missing-version-file'
        $null = Test-ActionResult 'Could not find.*missing-version-file' -Fails
    }
    trace {
        $env:INPUT_TOOLS = 'composer'
        $env:PACKAGIST_TOKEN = 'trace-tests-must-not-echo-this'
        foreach ($level in 'v','vv','vvv') {
            $env:verbose = $level
            $text = Test-ActionResult 'Setup PHP'
            if ($text.Contains($env:PACKAGIST_TOKEN)) { throw 'Trace exposed auth fixture' }
            if (($text -match '>>>>') -ne ($level.Length -gt 1)) { throw "Wrong trace level for $level" }
        }
    }
}
exit 0
