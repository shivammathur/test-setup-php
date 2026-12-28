$ErrorActionPreference = 'Stop'
$items = Get-Content canonical.json -Raw | ConvertFrom-Json
$results = $items | ForEach-Object -Parallel {
    $ErrorActionPreference = 'Stop'
    $ProgressPreference = 'SilentlyContinue'
    $path = Join-Path $env:RUNNER_TEMP $_.file
    $item = $_
    try {
        $response = Invoke-WebRequest -Uri $item.url -OutFile $path -PassThru -TimeoutSec 60
        $timestamp = $response.Headers['Last-Modified'] -join ','
        if ($path.EndsWith('.txt')) {
            [string[]] $rows = Get-Content $path
            [Array]::Sort($rows,[StringComparer]::Ordinal)
            $bytes = [Text.Encoding]::UTF8.GetBytes(($rows -join "`n"))
            $hash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes))
        } else {
            $hash = (Get-FileHash $path).Hash
        }
        $state = if ($hash -eq $item.sha256) { 'OK' } else { 'STALE' }
        "$state $($item.file) $hash $timestamp"
    } catch {
        "STALE $($item.file) $($_.Exception.Message)"
    }
} -ThrottleLimit 4
$results | Sort-Object | Write-Output
$good = @($results | Where-Object { $_.StartsWith('OK ') }).Count
Write-Host "CHECKED $good / $($items.Count)"
if ($good -ne 60) { throw 'The standard URLs do not all match the release yet.' }
