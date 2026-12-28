$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
function Fetch-Zip($entry, $path) {
    $out = Join-Path $env:RUNNER_TEMP "$($entry.file)"
    if ($entry.id) {
        $api = "repos/$($entry.repo)/actions/artifacts/$($entry.id)/zip"
        gh api $api > $out
        if ($LASTEXITCODE) { throw "Artifact $api download failed" }
    } else {
        Invoke-WebRequest -Uri $entry.url -OutFile $out -MaximumRetryCount 2 -RetryIntervalSec 10
    }
    $sha = (Get-FileHash $out).Hash.ToLowerInvariant()
    if ($sha -ne $entry.sha256) { throw "$out digest $sha does not match" }
    Write-Host "Verified $($entry.file) $sha"
    [IO.Compression.ZipFile]::ExtractToDirectory($out, $path, $true)
}
function Install-Provider($dll, $hash) {
    $root=[IO.Path]::GetPathRoot((Get-Location).Path)
    $lib=Join-Path $root 'usr/local/lib/enchant-2'
    $dict=Join-Path $root 'usr/local/share/enchant/hunspell'
    New-Item -ItemType Directory -Force -Path $lib,$dict | Out-Null
    if ((Get-FileHash $dll).Hash -ne $hash) { throw 'Incorrect provider' }
    Copy-Item $dll $lib -Force
    Set-Content "$dict/en_US.aff" -Encoding ascii -Value @('SET UTF-8','TRY etaoinshrdlucmfwypvbgkjqxz')
    Set-Content "$dict/en_US.dic" -Encoding ascii -Value @('5','hello','world','dictionary','build','windows')
}
