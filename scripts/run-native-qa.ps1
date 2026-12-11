param([Parameter(Mandatory)][string]$Arch, [Parameter(Mandatory)][string]$Run, [Parameter(Mandatory)][string]$Tag,
      [ValidateSet('compat','vanilla')][string]$Variant = 'compat')
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
New-Item -ItemType Directory -Force reports | Out-Null
$env:PATH = "$PWD\deps\bin;$env:PATH"
$exe = (Resolve-Path candidate/bin/curl.exe).Path
$version = & $exe --version
if ($LASTEXITCODE) { throw 'curl cannot start' }
$version | Tee-Object reports/version.txt
$expected = if ($Variant -eq 'compat') { 'true' } else { 'false' }
$features = @((($version | Where-Object { $_ -match '^Features:' }) -replace '^Features:\s*', '') -split '\s+')
$protocols = @((($version | Where-Object { $_ -match '^Protocols:' }) -replace '^Protocols:\s*', '') -split '\s+')
if (('NTLM' -in $features) -ne ($Variant -eq 'compat')) { throw 'Unexpected NTLM support' }
foreach ($protocol in @('smb','smbs')) {
    if (($protocol -in $protocols) -ne ($Variant -eq 'compat')) { throw "Unexpected $protocol support" }
}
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
@{run=$Run;tag=$Tag;variant=$Variant;arch=$Arch;machine=$machine;files=$files} | ConvertTo-Json -Depth 6 | Set-Content reports/artifact.json
Get-ChildItem deps/bin -File | ForEach-Object { @{file=$_.Name;sha256=(Get-FileHash $_.FullName -Algorithm SHA256).Hash} } |
    ConvertTo-Json -Depth 4 | Set-Content reports/runtime-dependencies.json
$failed = $false
python scripts/check-smb.py --curl $exe --expect-smb $expected --report reports/smb.json
if ($LASTEXITCODE) { $failed = $true }
python scripts/check-network.py --curl $exe --expect-ntlm $expected --report reports/network.json
if ($LASTEXITCODE) { $failed = $true }
if ($failed) { throw 'Native protocol validation failed' }
