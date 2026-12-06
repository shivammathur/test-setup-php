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
$common += @('/DLZMA_API_STATIC', 'tests/sdk.c')
$libraryPath = "/LIBPATH:$root/lib"
$staticCodecs = @('zlib_a.lib','libjpeg_a.lib','libwebp_a.lib','libsharpyuv_a.lib','libzstd_a.lib','bcrypt.lib','advapi32.lib')
Invoke-Native cl ($common + @('/Fedynamic.exe','/link',$libraryPath,'tiff.lib','liblzma_a.lib'))
Invoke-Native './dynamic.exe' @()
Invoke-Native cl ($common + @('/Festatic.exe','/link',$libraryPath,'tiff_a.lib','liblzma_a.lib') + $staticCodecs)
Invoke-Native './static.exe' @()
$zipFlags = @('/nologo','/MD','/W4','/WX','/O2',"/I$root/include")
if ($row.arch -eq 'x86') { $zipFlags += '/D_USE_32BIT_TIME_T=1' }
Invoke-Native cl ($zipFlags + @('/DZIP_STATIC','builder/.github/ci/check-libzip.c','/Fezip-static.exe','/link',$libraryPath,'libzip_a.lib','libbz2_a.lib','zlib_a.lib','liblzma_a.lib','bcrypt.lib','advapi32.lib'))
Invoke-Native './zip-static.exe' @()
Invoke-Native cl @('/nologo','/MD','/W3',"/I$root/include",'tests/ffi.c','/Feffi-test.exe','/link',$libraryPath,'libffi.lib','advapi32.lib')
Invoke-Native './ffi-test.exe' @()
if ($row.arch -ne 'arm64') {
    Invoke-Native cl @('/nologo','/MD','/W3',"/I$root/include",'tests/rrd.c','/Ferrd-test.exe','/link',$libraryPath,'librrd-8.lib')
    Invoke-Native './rrd-test.exe' @()
}
@{passed=$true; php=$row.php; key=$row.key; arch=$row.arch; vs=$row.vs; phase=$row.phase; packages=$proof} |
    ConvertTo-Json -Depth 5 | Set-Content reports/native.json
