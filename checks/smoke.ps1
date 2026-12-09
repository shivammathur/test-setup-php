$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
New-Item -ItemType Directory -Force results | Out-Null
$name = $env:EXPECTED_EXTENSION
$module = switch ($name) { 'pecl_http' { 'http' } 'pcsc' { 'PC/SC' } default { $name } }
$dllName = if ($name -eq 'pecl_http') { 'http' } else { $name }
$result = [ordered]@{ extension = $name; ts = $env:EXPECTED_TS; setup = $env:SETUP_OUTCOME; input = $env:EXTENSION_INPUT; run_id = $env:GITHUB_RUN_ID; status = 'fail'; errors = @(); dlls = @() }
if (Test-Path results/candidate.json) { $result.candidate = Get-Content results/candidate.json -Raw | ConvertFrom-Json }
if (Test-Path results/metadata-refresh.json) { $result.metadata_refresh = Get-Content results/metadata-refresh.json -Raw | ConvertFrom-Json }
try {
    $php = (Get-Command php -ErrorAction Stop).Source
    $result.php_binary = $php
    $result.php_sha256 = (Get-FileHash $php -Algorithm SHA256).Hash
    $arguments = @('-d', 'display_errors=stderr', '-d', 'display_startup_errors=1', '-d', 'error_reporting=-1', '-d', 'apc.enable_cli=1', '-d', 'wincache.enablecli=1', '-d', 'opcache.enable_cli=0')
    $out = & $php @arguments checks/smoke.php $name 2> results/stderr.txt
    $code = $LASTEXITCODE
    $out | Set-Content results/stdout.txt
    $stderr = Get-Content results/stderr.txt -Raw -ErrorAction SilentlyContinue
    if ($code -ne 0) { $result.errors += "PHP exited with $code" }
    if ($stderr) { $result.errors += $stderr; Write-Host $stderr }
    if ($code -eq 0 -and -not $stderr) {
        $result.runtime = ($out -join "`n") | ConvertFrom-Json
        if ($result.runtime.status -ne 'pass') { $result.errors += 'Runtime did not pass' }
    }
    & $php --ini *> results/ini.txt
    & $php -m *> results/modules.txt
    $result.modules_exit = $LASTEXITCODE
    & $php --ri $module *> results/extension-info.txt
    $result.info_exit = $LASTEXITCODE
    if ($LASTEXITCODE -ne 0) { $result.errors += 'php --ri failed' }
    $root = Split-Path $php
    Copy-Item "$root/php.ini" results/php.ini -ErrorAction SilentlyContinue
    $dlls = @(Get-ChildItem "$root/ext" -File | Where-Object { $_.Name -match "^php_$([regex]::Escape($dllName))(_\d+)?\.dll$" })
    if ($dlls.Count -eq 0) { $result.errors += 'Extension DLL not found' }
    foreach ($dll in $dlls) {
        $bytes = [IO.File]::ReadAllBytes($dll.FullName)
        $offset = [BitConverter]::ToInt32($bytes, 0x3c)
        $machine = [BitConverter]::ToUInt16($bytes, $offset + 4)
        $result.dlls += @{ name = $dll.Name; file_version = $dll.VersionInfo.FileVersion; bytes = $dll.Length; sha256 = (Get-FileHash $dll.FullName -Algorithm SHA256).Hash; machine = $machine.ToString('X4') }
        if ($machine -ne 0x8664) { $result.errors += "$($dll.Name) is not x64" }
        if (Test-Path "$root/deplister.exe") { & "$root/deplister.exe" $dll.FullName *> "results/$($dll.BaseName)-dependencies.txt" }
    }
    if ($result.candidate -and $result.dlls[0].sha256 -ne $result.candidate.dll_sha256) { $result.errors += 'Installed DLL differs from validated candidate' }
    if ($result.runtime.version -ne $env:EXPECTED_VERSION) { $result.errors += 'Unexpected extension version' }
    if ($result.dlls.Count -ne 1 -or $result.dlls[0].sha256 -ne $env:EXPECTED_DLL_SHA256) { $result.errors += 'Installed DLL does not match the published fixed build' }
    if ($env:SETUP_OUTCOME -ne 'success') { $result.errors += "setup-php outcome: $env:SETUP_OUTCOME" }
    if ($result.errors.Count -eq 0) { $result.status = 'pass' }
} catch { $result.errors += ($_ | Out-String) }
$result | ConvertTo-Json -Depth 10 | Tee-Object -FilePath results/result.json
"| $name | $env:EXPECTED_TS | $($result.status) | $($result.runtime.version) |" >> $env:GITHUB_STEP_SUMMARY
if ($result.status -ne 'pass') { exit 1 }
exit 0
