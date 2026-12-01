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
Invoke-Native cl @('/nologo','/MD','/W3',"/I$root/include/apache2_4",'tests/apache-sdk.c','/Feapache-sdk.exe','/link',"$root/lib/apache2_4/nghttp2.lib")
Invoke-Native './apache-sdk.exe' @()
$system = @('kernel32.lib','user32.lib','gdi32.lib','advapi32.lib','ws2_32.lib','bcrypt.lib','shell32.lib')
foreach ($iconv in @('libiconv.lib','libiconv_a.lib')) {
    Invoke-Native cl ($common + @('tests/windows-sdk.c','/Fesdk-test.exe','/link',"/LIBPATH:$root/lib",'libffi.lib','nghttp2.lib','libzstd_a.lib','libxpm_a.lib',$iconv) + $system)
    Invoke-Native './sdk-test.exe' @()
}
Invoke-Native cl ($common + @('builder/.github/ci/check-libtiff.c','/Fetiff-test.exe','/link',"/LIBPATH:$root/lib",'tiff.lib'))
Invoke-Native './tiff-test.exe' @()
if ($row.pecl) {
    Invoke-Native cl ($common + @('tests/pecl-consumers.c','/Fepecl-test.exe','/link',"/LIBPATH:$root/lib",'librrd-8.lib','librdkafka.lib'))
    Invoke-Native './pecl-test.exe' @()
}
@{passed=$true; php=$row.php; arch=$row.arch; vs=$row.vs; phase=$row.phase; packages=$proof} |
    ConvertTo-Json -Depth 5 | Set-Content reports/native.json
