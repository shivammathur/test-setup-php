# Same commit snapshots and archive formats used for the uses steps.
# Compare codeload separately because the runner logs combine transfer, extraction, and copying.
$ErrorActionPreference = 'Stop'
$refs = Get-Content ./snapshots.json -Raw | ConvertFrom-Json -AsHashtable
$labels = @('full','pr','testable','explicit')
$format = if ($IsWindows) { 'legacy.zip' } else { 'legacy.tar.gz' }
$root = Join-Path $env:RUNNER_TEMP 'archive-timing'
New-Item $root -ItemType Directory | Out-Null
$sw = [System.Diagnostics.Stopwatch]::new()
function Get-Order([int]$round) {
    foreach ($offset in 0,1,3,2) { $labels[($round + $offset) % 4] }
}

# Round 0 warms each URL. Rotate the order over the next 12 rounds.
for ($i = 0; $i -le 12; $i++) {
    foreach ($label in (Get-Order $i)) {
        $sha = $refs[$label].ref
        $url = "https://codeload.github.com/$env:GITHUB_REPOSITORY/$format/$sha"
        $file = Join-Path $root "$label.$format"
        $result = & curl --silent --show-error --fail --max-time 30 --output $file --write-out '%{size_download} %{time_starttransfer} %{time_total} %{http_code}' $url
        if ($LASTEXITCODE -ne 0) {
            if ($result -match ' (403|429)$') { throw "Codeload rate limit: $result" }
            Write-Warning "Skipped $label round $i after a failed download: $result"
            continue
        }
        Write-Output "DOWNLOAD $i $label $result"
        Start-Sleep -Milliseconds 250
    }
}

# Extract into a fresh directory with the same tools as actions/runner.
# Measure only extraction, excluding cleanup and validation.
for ($i = 0; $i -le 24; $i++) {
    foreach ($label in (Get-Order $i)) {
        $file = Join-Path $root "$label.$format"
        $dest = Join-Path $root ([guid]::NewGuid().ToString())
        [IO.Directory]::CreateDirectory($dest) | Out-Null
        $sw.Restart()
        if ($IsWindows) {
            [System.IO.Compression.ZipFile]::ExtractToDirectory($file, $dest)
        } else {
            & tar -xzf $file -C $dest
            if ($LASTEXITCODE -ne 0) { throw "Cannot extract $file" }
        }
        $sw.Stop()
        $ms = $sw.Elapsed.TotalMilliseconds.ToString('F3', [cultureinfo]::InvariantCulture)
        $count = [IO.Directory]::GetFiles($dest, '*', [IO.SearchOption]::AllDirectories).Length
        if ($count -ne $refs[$label].files) { throw "Unexpected file count in $label = $count" }
        Write-Output "EXTRACT $i $label $ms $count"
        [IO.Directory]::Delete($dest, $true)
    }
}
