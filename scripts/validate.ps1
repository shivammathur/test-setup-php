param([string] $Extension, [string] $Version, [string] $PhpVersion, [string] $ThreadSafety)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
$php = (Get-Command php).Source
$phpDir = Split-Path $php
$evidence = New-Item -ItemType Directory -Path evidence -Force
$probe = Join-Path $PSScriptRoot 'probe.php'
$name = "php_$Extension-$Version-$PhpVersion-$ThreadSafety-vs16-x64.zip"
$artifact = @(Get-Item "rebuilt/$Extension/$Version/$name")
if ($artifact.Count -ne 1) { throw "Expected one artifact named $name" }
$report = [ordered]@{ php = $PhpVersion; ts = $ThreadSafety; extension = $Extension; version = $Version; artifact_sha256 = (Get-FileHash $artifact[0].FullName).Hash }
if ($Extension -eq 'amqp') {
    $output = & $php $probe $Extension $Version 2>&1 | Out-String
    $report.published_exit = $LASTEXITCODE
    $output | Set-Content (Join-Path $evidence 'published-probe.txt')
    $report.installed_dlls = @(Get-ChildItem $phpDir -Recurse -Filter '*.dll' | Where-Object { $_.Name -match 'amqp|rabbitmq' } | ForEach-Object { @{ path = $_.FullName; sha256 = (Get-FileHash $_.FullName).Hash } })
    $url = "https://downloads.php.net/~windows/pecl/releases/amqp/$Version/$name"
    $response = Invoke-WebRequest $url -OutFile (Join-Path $evidence $name) -PassThru
    $report.download_headers = $response.Headers
    $report.download_sha256 = (Get-FileHash (Join-Path $evidence $name)).Hash
    $report.download_matches_build = $report.download_sha256 -eq $report.artifact_sha256
}
$unpacked = Join-Path $env:RUNNER_TEMP 'rebuilt-extension'
Expand-Archive $artifact[0].FullName $unpacked -Force
Get-ChildItem $unpacked -Recurse -Filter '*.dll' | ForEach-Object {
    $target = if ($_.Name -eq "php_$Extension.dll") { Join-Path $phpDir 'ext' } else { $phpDir }
    Copy-Item $_.FullName $target -Force
}
$oldPath = $env:PATH
try {
    $env:PATH = "$phpDir;$env:SystemRoot\System32;$env:SystemRoot"
    $output = & $php -n -d "extension=$phpDir\ext\php_$Extension.dll" $probe $Extension $Version 2>&1 | Out-String
    $report.rebuilt_exit = $LASTEXITCODE
    $output | Set-Content (Join-Path $evidence 'rebuilt-probe.txt')
    & $php -n -d "extension=$phpDir\ext\php_$Extension.dll" --ri $Extension 2>&1 | Set-Content (Join-Path $evidence 'extension-info.txt')
} finally { $env:PATH = $oldPath }
$report | ConvertTo-Json -Depth 10 | Tee-Object -FilePath (Join-Path $evidence 'report.json')
if ($report.rebuilt_exit -ne 0) { throw "Rebuilt $Extension failed: $output" }
