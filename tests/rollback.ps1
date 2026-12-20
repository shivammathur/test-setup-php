$ErrorActionPreference = 'Stop'
. ./src/scripts/win32/php/Merge-PhpUpdate.ps1
$root = Join-Path $env:RUNNER_TEMP 'merge'
$stage = (New-Item -Type Directory "$root\stage").FullName
$destination = (New-Item -Type Directory "$root\destination").FullName
# Put the locked file in a subdirectory so a replacement and an addition precede it.
foreach ($folder in $stage,$destination) {
    New-Item -Type Directory "$folder\ext" | Out-Null
    Copy-Item C:\tools\php\php.exe "$folder\php.exe"
    Copy-Item C:\tools\php\ext\php_gd.dll "$folder\ext\php_gd.dll"
}
Set-Content "$stage\new.txt" 'staged'
Set-Content "$destination\php.exe" 'original'
$lock = [IO.File]::OpenRead("$destination\ext\php_gd.dll")
try {
    try {
        Merge-PhpUpdate $stage $destination
        throw 'Update went through despite a locked DLL'
    } catch [IO.IOException] {
        if ((Test-Path "$stage\php.exe") -or (Test-Path "$stage\new.txt")) { throw 'No partial merge exercised' }
    }
} finally {
    $lock.Dispose()
}
if ((Get-Content "$destination\php.exe") -ne 'original' -or (Test-Path "$destination\new.txt") -or
    @(Get-ChildItem $destination).Count -ne 2) { throw 'Rollback did not restore original files' }
