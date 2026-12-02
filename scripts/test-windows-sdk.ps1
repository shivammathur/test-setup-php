$ErrorActionPreference = 'Stop'
$row = $env:NATIVE_ROW | ConvertFrom-Json
$root = Join-Path $PWD 'sdk'
New-Item $root -ItemType Directory -Force | Out-Null
New-Item reports -ItemType Directory -Force | Out-Null
$proof = @()
foreach ($pkg in $row.packages) {
    $file = Join-Path $env:RUNNER_TEMP ($pkg.name + '.zip')
    if ($pkg.url -like 'https://api.github.com/*') {
        Invoke-WebRequest -Uri $pkg.url -Headers @{Authorization="Bearer $env:GH_TOKEN";Accept='application/vnd.github+json'} -MaximumRetryCount 3 -RetryIntervalSec 8 -OutFile $file
    } else {
        Invoke-WebRequest -Uri $pkg.url -MaximumRetryCount 3 -RetryIntervalSec 8 -OutFile $file
    }
    $sha = (Get-FileHash $file).Hash.ToLowerInvariant()
    if ($sha -ne $pkg.sha256) { throw "Hash mismatch for $($pkg.name)" }
    Expand-Archive -Path $file -DestinationPath $root -Force
    $proof += @{name=$pkg.name; sha256=$sha; source=$pkg.url}
}
$env:PATH = "$root/bin;$env:PATH"
function Invoke-Native([string]$file,[string[]]$argv) {
    & $file @argv
    if ($LASTEXITCODE -ne 0) { throw "$file exited with $LASTEXITCODE" }
}
$common = @('/nologo','/MD','/W3',"/I$root/include")
$opts = $common + @('tests/openssl-sdk.c', '/Feopenssl-sdk.exe')
$libs = @("/LIBPATH:$root/lib",'libcrypto.lib','libssl.lib')
if ($row.pecl) {
    $opts += '/DTEST_PECL'
    $libs += @('librdkafka.lib','rabbitmq.4.lib')
}
Invoke-Native cl ($opts + @('/link') + $libs)
Invoke-Native './openssl-sdk.exe' @($row.openssl)
@{passed=$true; php=$row.php; key=$row.key; arch=$row.arch; vs=$row.vs; phase=$row.phase; packages=$proof} |
    ConvertTo-Json -Depth 5 | Set-Content reports/native.json
