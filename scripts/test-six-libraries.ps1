param([Parameter(Mandatory)] [string] $RuntimePlan)
$ErrorActionPreference = 'Stop'
$entry = Get-Content $RuntimePlan -Raw | ConvertFrom-Json
$rows = @()
$portFile = Join-Path $env:RUNNER_TEMP 'winlibs-h2-port.txt'
Remove-Item $portFile -ErrorAction SilentlyContinue
$server = Start-Process node -ArgumentList @('tests/h2-server.cjs',$portFile) -PassThru -NoNewWindow
try {
    for ($i=0; $i -lt 50 -and !(Test-Path $portFile); $i++) { Start-Sleep -Milliseconds 200 }
    $port = [int](Get-Content $portFile -Raw)
    foreach ($expected in $entry.archives) {
        $zip = @(Get-ChildItem artifacts -Filter $expected.name -File -Recurse)
        if ($zip.Count -ne 1) { throw "Missing $($expected.name)" }
        $hash = (Get-FileHash $zip[0].FullName).Hash.ToLowerInvariant()
        if ($hash -ne $expected.sha256) { throw "Unexpected hash for $($expected.name)" }
        $out = Join-Path $env:RUNNER_TEMP ("six-" + $zip[0].BaseName)
        Expand-Archive $zip[0].FullName $out -Force
        $prev = $env:PATH
        try {
            $env:PATH = "$out;$prev"
            $php = Join-Path $out 'php.exe'
            $opts = @('-n','-d',"extension_dir=$out/ext")
            foreach ($ext in @('curl','gd','iconv','xsl','zip')) {
                if (Test-Path "$out/ext/php_$ext.dll") { $opts += @('-d',"extension=$ext") }
            }
            & $php @opts tests/six-libraries.php $port
            if ($LASTEXITCODE) { throw "Runtime checks failed for $($zip[0].Name)" }
            $rows += @{name=$expected.name; sha256=$hash; run=$entry.run_id}
        } finally { $env:PATH = $prev }
    }
    if ($rows.Count -ne 4) { throw 'Expected x86 and x64 TS and NTS artifacts' }
    $rows | ConvertTo-Json -Depth 4 | Set-Content reports/six-libraries.json
} finally {
    if (!$server.HasExited) { Stop-Process -Id $server.Id }
}
