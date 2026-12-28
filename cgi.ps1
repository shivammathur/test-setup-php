. ./common.ps1
$case=Get-Content cgi.json -Raw | ConvertFrom-Json
$folder=Join-Path $env:RUNNER_TEMP 'runtime'
Fetch-Zip $case.artifact $folder
$zip=Join-Path $folder $case.file
Write-Host "Runtime $($case.file) $((Get-FileHash $zip).Hash)"
$dir=Join-Path $env:RUNNER_TEMP 'php'
[IO.Compression.ZipFile]::ExtractToDirectory($zip,$dir)
$env:TEST_PHP_EXECUTABLE="$dir\php.exe"
$env:TEST_PHP_CGI_EXECUTABLE="$dir\php-cgi.exe"
$env:NO_INTERACTION='1'
$env:REPORT_EXIT_STATUS='1'
$env:SKIP_ONLINE_TESTS='1'
$env:SKIP_IO_CAPTURE_TESTS='1'
$env:PATH="$dir;$env:PATH"
Set-Location source
if ((git rev-parse HEAD) -ne $case.source) { throw 'Unexpected PHP source' }
$opts=@('-n','-d',"extension_dir=$dir\ext")
if ($env:EXTENSIONS -eq 'enabled') {
    $opts+=@('-d','extension=php_sodium.dll','-d','extension=php_enchant.dll')
}
$state=& "$dir\php.exe" @opts -r 'echo json_encode([extension_loaded("sodium"),extension_loaded("enchant")]);'
if ($LASTEXITCODE -or $state -ne $(if ($env:EXTENSIONS -eq 'enabled') {'[true,true]'} else {'[false,false]'})) { throw "Unexpected extensions $state" }
Write-Host "Extensions $env:EXTENSIONS $state"
foreach ($pass in 1..2) {
    $lines=& "$dir\php.exe" -n ./run-tests.php -p "$dir\php.exe" @opts -q --offline --no-progress --show-diff --set-timeout 120 sapi/cgi/tests
    $status=$LASTEXITCODE
    $lines | Write-Host
    $passed=@($lines | Where-Object { $_ -match 'PASS .*[/\\](004|008|apache_response_headers)\.phpt\]' })
    if ($status -or $passed.Count -ne 3) { throw "CGI run $pass had exit code $status with $($passed.Count) of 3 required tests passed" }
    Write-Host "Confirmed $env:EXTENSIONS pass $pass"
}
