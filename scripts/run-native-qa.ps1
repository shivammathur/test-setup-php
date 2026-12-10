param([Parameter(Mandatory)][string]$Arch, [Parameter(Mandatory)][string]$Run, [Parameter(Mandatory)][string]$Tag)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
New-Item -ItemType Directory -Force reports | Out-Null
$env:PATH = "$PWD\deps\bin;$env:PATH"
$exe = (Resolve-Path candidate/bin/curl.exe).Path
$version = & $exe --version
if ($LASTEXITCODE) { throw 'curl cannot start' }
$version | Tee-Object reports/version.txt
$triplet = @{ x64='x86_64'; x86='i386'; arm64='aarch64' }[$Arch]
if ($version[0] -notmatch "^curl 8\.24\.0 \($triplet-pc-win32\)") { throw 'Wrong curl version or architecture identity' }
$bytes = [IO.File]::ReadAllBytes($exe)
$pe = [BitConverter]::ToInt32($bytes, 0x3c)
$machine = [BitConverter]::ToUInt16($bytes, $pe + 4)
if ($machine -ne @{x64=0x8664;x86=0x14c;arm64=0xaa64}[$Arch]) { throw 'Wrong executable machine' }
foreach ($file in @('lib/libcurl_a.lib','lib/libcurl_a.pdb','bin/curl.pdb','include/curl/curlver.h','share/sbom/libcurl.cdx.json','share/sbom/libcurl.spdx.json')) {
    if (!(Test-Path "candidate/$file")) { throw "Missing package file: $file" }
}
$bom = Get-Content candidate/share/sbom/libcurl.cdx.json -Raw | ConvertFrom-Json
if ($bom.metadata.component.version -notmatch '^8\.24\.0') { throw 'Wrong SBOM version' }
$files = @(Get-ChildItem candidate -Recurse -File | ForEach-Object {
    @{file=[IO.Path]::GetRelativePath((Resolve-Path candidate).Path,$_.FullName);sha256=(Get-FileHash $_.FullName -Algorithm SHA256).Hash}
})
@{run=$Run;tag=$Tag;arch=$Arch;machine=$machine;files=$files} | ConvertTo-Json -Depth 6 | Set-Content reports/artifact.json
Get-ChildItem deps/bin -File | ForEach-Object { @{file=$_.Name;sha256=(Get-FileHash $_.FullName -Algorithm SHA256).Hash} } |
    ConvertTo-Json -Depth 4 | Set-Content reports/runtime-dependencies.json
$failed = $false
python scripts/check-smb.py --curl $exe --expect-smb true --report reports/smb.json
if ($LASTEXITCODE) { $failed = $true }
python scripts/check-network.py --curl $exe --report reports/network.json
if ($LASTEXITCODE) { $failed = $true }
if ($failed) { throw 'Native protocol validation failed' }
