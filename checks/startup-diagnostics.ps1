$ErrorActionPreference = 'Continue'
$PSNativeCommandUseErrorActionPreference = $false
New-Item -ItemType Directory -Force results | Out-Null
$name = $env:EXPECTED_EXTENSION
$php = (Get-Command php).Source
$ext = Join-Path (Split-Path $php) "ext/php_$name.dll"
$cases = @(
    @{ label = 'without-extensions'; args = @('-n', '-r', 'echo "baseline OK", PHP_EOL;') },
    @{ label = 'isolated-load'; args = @('-n', '-d', "extension=$ext", '-d', 'display_startup_errors=1', '-r', 'echo "startup OK", PHP_EOL;') },
    @{ label = 'isolated-info'; args = @('-n', '-d', "extension=$ext", '--ri', $name) },
    @{ label = 'configured-startup'; args = @('-r', 'echo "startup OK", PHP_EOL;') }
)
$rows = foreach ($case in $cases) {
    & $php @($case.args) *> "results/$($case.label).txt"
    [pscustomobject]@{ case = $case.label; exit = $LASTEXITCODE }
}
$rows | ConvertTo-Json | Tee-Object results/startup-cases.json
Get-ChildItem 'C:/Program Files (x86)/Windows Kits/10/Debuggers/x64/cdb.exe' -ErrorAction SilentlyContinue | ForEach-Object {
    & $_.FullName -g -G -c 'sxe av; g; .ecxr; k; q' $php -n -d "extension=$ext" -r 'echo "startup OK";' *> results/debugger.txt
}
exit 0
