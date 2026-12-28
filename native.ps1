. ./common.ps1
$case=(Get-Content native.json -Raw | ConvertFrom-Json -AsHashtable)[$env:CASE]
if (!$case) { throw 'No matching native case' }
$dir=Join-Path $PWD 'sdk'
foreach ($p in $case.packages) { Fetch-Zip $p $dir }
Install-Provider "$dir/bin/libenchant2_hunspell.dll" $case.provider
$env:PATH="$dir/bin;$env:PATH"
foreach ($link in 'static','dynamic') {
    $flags=if ($link -eq 'static') { @('/DSODIUM_STATIC','/MT','libsodium_a.lib') } else { @('/MD','libsodium.lib') }
    cl.exe /nologo /W3 /std:c11 /I"$dir/include" native.c @flags libenchant2.lib advapi32.lib bcrypt.lib /Fe:"$link.exe" /link "/LIBPATH:$dir/lib"
    if ($LASTEXITCODE) { throw "Compile failed $link" }
    $imports=dumpbin.exe /dependents "$link.exe"
    if ($LASTEXITCODE -or (($imports -match 'libsodium\.dll').Count -gt 0) -ne ($link -eq 'dynamic')) { throw "Unexpected linkage $link" }
    & ".\$link.exe"
    if ($LASTEXITCODE) { throw "Native test failed $link" }
    Write-Host "PASS $env:CASE $link"
}
