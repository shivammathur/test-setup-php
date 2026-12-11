$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$target = $env:QA_TARGET | ConvertFrom-Json
$workspace = (Get-Location).Path
$source = Join-Path $workspace 'source'
$reports = Join-Path $workspace 'reports'
New-Item -ItemType Directory -Force $reports | Out-Null
$buildDirectory = Join-Path $env:RUNNER_TEMP 'phpt-reproduction'
$phpDirectory = Join-Path $buildDirectory 'phpbin'
$suffix = if ($target.ts -eq 'nts') { '-nts' } else { '' }
$pattern = '^php-\d+\.\d+\..+?' + $suffix + '-Win32-v[sc]\d+-' + $target.arch + '\.zip$'
$zips = @(Get-ChildItem artifacts -Recurse -File | Where-Object { $_.Name -match $pattern -and ($target.ts -eq 'nts' -or $_.Name -notmatch '-nts-') })
if ($zips.Count -ne 1) { throw "Expected one runtime ZIP: $pattern" }
Expand-Archive $zips[0].FullName $phpDirectory -Force
$php = Join-Path $phpDirectory 'php.exe'
$env:PATH = "$phpDirectory;$env:PATH"
$env:TEST_PHP_EXECUTABLE = $php
$env:TEST_PHP_CGI_EXECUTABLE = Join-Path $phpDirectory 'php-cgi.exe'
$env:TEST_PHPDBG_EXECUTABLE = Join-Path $phpDirectory 'phpdbg.exe'
$env:NO_INTERACTION = '1'
$env:REPORT_EXIT_STATUS = '1'
$env:SKIP_IO_CAPTURE_TESTS = '1'
. "$workspace/builder/php/BuildPhp/private/Set-PhpIniForTests.ps1"
$actualSource = (& git -C $source rev-parse HEAD).Trim()
if ($actualSource -ne $target.sha) { throw 'Unexpected PHP source commit' }
$results = @()
$modes = if ($target.type -eq 'ext') { @('original', 'without-curl') } else { @('original') }
foreach ($mode in $modes) {
  Set-PhpIniForTests -BuildDirectory $buildDirectory -Arch $target.arch -Opcache $target.opcache -TestType $target.type
  if ($mode -eq 'without-curl') {
    foreach ($file in @('php.ini', 'php-test.ini')) {
      $path = Join-Path $phpDirectory $file
      @(Get-Content $path | Where-Object { $_ -notmatch '^\s*extension\s*=\s*(?:php_)?curl(?:\.dll)?\s*$' }) | Set-Content $path
    }
  }
  $ini = Join-Path $phpDirectory 'php-test.ini'
  Copy-Item $ini (Join-Path $reports "$mode.ini")
  $loaded = & $php -n -c $ini -r 'echo json_encode(["curl_loaded" => extension_loaded("curl"), "opcache_enabled" => ini_get("opcache.enable_cli"), "php" => PHP_VERSION]);'
  if ($LASTEXITCODE -ne 0) { throw 'PHP startup failed' }
  $loaded = $loaded | ConvertFrom-Json
  if (($mode -eq 'without-curl' -or $target.type -eq 'php') -and $loaded.curl_loaded) { throw 'curl must be unloaded for this control' }
  if ($mode -eq 'original' -and $target.type -eq 'ext' -and !$loaded.curl_loaded) { throw 'Original extension configuration must load curl' }
  for ($iteration = 1; $iteration -le 10; $iteration++) {
    $prefix = Join-Path $reports "$mode-$iteration"
    $env:TEST_PHP_JUNIT = "$prefix.xml"
    $arguments = @('-n', '-d', 'open_basedir=', '-d', 'output_buffering=0', 'run-tests.php', '-p', $php, '-n', '-c', $ini, '-q', '--offline', '--show-diff', '--set-timeout', '120', $target.test)
    $quoted = foreach ($value in $arguments) { '"' + (($value -replace '(\\+)(?="|$)', '$1$1') -replace '"', '\"') + '"' }
    $process = Start-Process -FilePath $php -ArgumentList ($quoted -join ' ') -WorkingDirectory $source -NoNewWindow -PassThru -RedirectStandardOutput "$prefix.log" -RedirectStandardError "$prefix.stderr"
    if (!$process.WaitForExit(180000)) { $process.Kill($true); throw 'The isolated PHPT runner timed out' }
    $exitCode = $process.ExitCode
    $process.Dispose()
    Get-Content "$prefix.log" | Write-Output
    if (!(Test-Path "$prefix.xml")) { throw "Missing JUnit report: $prefix" }
    [xml]$junit = Get-Content "$prefix.xml" -Raw
    $cases = @($junit.SelectNodes('//testcase'))
    $failures = @($junit.SelectNodes('//testcase/failure|//testcase/error'))
    $skipped = @($junit.SelectNodes('//testcase/skipped'))
    $results += @{ mode=$mode; iteration=$iteration; exit_code=$exitCode; cases=$cases.Count; failures=$failures.Count; skipped=$skipped.Count; curl_loaded=$loaded.curl_loaded }
  }
}
@{ target=$target; source_sha=$actualSource; artifact=$zips[0].Name; sha256=(Get-FileHash $zips[0].FullName -Algorithm SHA256).Hash; results=$results } | ConvertTo-Json -Depth 10 | Set-Content "$reports/results.json"
if (@($results | Where-Object { $_.exit_code -ne 0 -or $_.cases -ne 1 -or $_.failures -ne 0 -or $_.skipped -ne 0 }).Count) { throw 'A source failure reproduced; inspect the per-attempt reports' }
