$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$items = Get-Content canonical.json -Raw | ConvertFrom-Json
$items = @($items | Where-Object { $_.file -match '(x86|x64)(-staging\.txt|\.zip)$' })
$bad = 0
foreach ($item in $items) {
    $path = Join-Path $env:RUNNER_TEMP $item.file
    $response = Invoke-WebRequest -Uri $item.url -OutFile $path -PassThru -TimeoutSec 45 -SkipHttpErrorCheck -UseBasicParsing
    $h = $response.Headers
    $details = "$($item.file) $($response.StatusCode) $($h['Server']) $($h['CDN-Cache']) $($h['CDN-CachedAt']) $($h['Last-Modified'])"
    $hash = ''
    if ($response.StatusCode -eq 200) {
        if ($path.EndsWith('.txt')) {
            [string[]] $rows = Get-Content $path
            [Array]::Sort($rows,[StringComparer]::Ordinal)
            $bytes = [Text.Encoding]::UTF8.GetBytes(($rows -join "`n"))
            $hash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes))
        } else {
            $hash = (Get-FileHash $path).Hash
        }
    }
    if ($hash -eq $item.sha256) {
        Write-Host "OK $details"
    } else {
        Write-Host "STALE $details"
        $bad++
    }
}
Write-Host "CHECKED $($items.Count - $bad) / $($items.Count)"
if ($bad -or $items.Count -ne 26) { throw "Unexpected response from $bad downloads" }
