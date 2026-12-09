$ErrorActionPreference = 'Stop'
$name = $env:EXPECTED_EXTENSION
$filename = "php_$name-$env:CANDIDATE_VERSION-8.6-$env:EXPECTED_TS-vs18-x64.zip"
$archives = @(Get-ChildItem candidate -Recurse -File -Filter $filename | Where-Object { $_.FullName -notmatch '[\\/]logs[\\/]' })
if ($archives.Count -ne 1) { throw "Expected one candidate archive: $filename; got $($archives.Count)" }
$archive = $archives[0]
Expand-Archive -LiteralPath $archive.FullName -DestinationPath extracted -Force
$dlls = @(Get-ChildItem extracted -Recurse -File -Filter "php_$name.dll")
if ($dlls.Count -ne 1) { throw "Expected one extension DLL, got $($dlls.Count)" }
$phpDir = Split-Path (Get-Command php).Source
$cache = Join-Path $phpDir "ext/$name-$env:CANDIDATE_VERSION"
Copy-Item -LiteralPath $dlls[0].FullName -Destination $cache -Force
New-Item -ItemType Directory -Path results -Force > $null
@{
    source = 'builder artifact, staged in setup-php version cache'
    build_run = $env:CANDIDATE_BUILD_RUN
    archive = $filename
    archive_sha256 = (Get-FileHash $archive.FullName -Algorithm SHA256).Hash
    dll_sha256 = (Get-FileHash $dlls[0].FullName -Algorithm SHA256).Hash
} | ConvertTo-Json | Set-Content results/candidate.json
