param([string]$Target)
$ErrorActionPreference = 'Stop'
$rows = @(Get-Content runtime-plan.json -Raw | ConvertFrom-Json | Where-Object php -eq $Target)
if ($rows.Count -ne 1 -or $rows[0].archives.Count -ne 4) { throw "Incomplete plan for $Target" }
$row = $rows[0]
$pgBin = $env:PGBIN
if (-not $pgBin -or -not (Test-Path "$pgBin/initdb.exe")) {
    $pgBin = (Get-ChildItem "$env:ProgramFiles/PostgreSQL/*/bin/initdb.exe" | Sort-Object { [version]$_.Directory.Parent.Name } -Descending | Select-Object -First 1).DirectoryName
}
if (-not $pgBin) { throw 'PostgreSQL server tools unavailable' }
$cluster = Join-Path $env:RUNNER_TEMP 'pg-libpq-qa'
$env:PGUSER = 'postgres'
$env:PGPASSWORD = [guid]::NewGuid().ToString('N')
$pwfile = Join-Path $env:RUNNER_TEMP 'pg-init-password'
Set-Content $pwfile -Value $env:PGPASSWORD -Encoding ascii
function Invoke-Checked([string]$program, [string[]]$arguments) {
    & $program @arguments
    if ($LASTEXITCODE -ne 0) { throw "$program exited with $LASTEXITCODE" }
}
Invoke-Checked "$pgBin/initdb.exe" @('-D',$cluster,'-U',$env:PGUSER,'-A','scram-sha-256','--encoding=UTF8',"--pwfile=$pwfile")
Remove-Item -LiteralPath $pwfile
$env:PGSSLROOTCERT = "$cluster/server.crt"
Invoke-Checked 'openssl' @('req','-new','-x509','-nodes','-newkey','rsa:2048','-days','1','-subj','/CN=localhost','-addext','subjectAltName=DNS:localhost,IP:127.0.0.1','-keyout',"$cluster/server.key",'-out',$env:PGSSLROOTCERT)
@"
listen_addresses = '127.0.0.1'
port = 55432
ssl = on
ssl_cert_file = 'server.crt'
ssl_key_file = 'server.key'
"@ | Add-Content "$cluster/postgresql.conf" -Encoding ascii
$log = Join-Path $env:RUNNER_TEMP 'pg-libpq-qa.log'
New-Item reports -ItemType Directory -Force | Out-Null
try {
    Invoke-Checked "$pgBin/pg_ctl.exe" @('start','-D',$cluster,'-l',$log,'-w','-t','60')
    $results = foreach ($pkg in $row.archives) {
        $file = Get-Item (Join-Path artifacts $pkg.name)
        $hash = (Get-FileHash $file).Hash.ToLowerInvariant()
        if ($hash -ne $pkg.sha256) { throw "Wrong artifact for $($pkg.name)" }
        $runtime = Join-Path $env:RUNNER_TEMP ("php-" + $pkg.arch + "-" + $pkg.ts)
        Expand-Archive -Path $file.FullName -DestinationPath $runtime
        if ((Get-FileHash "$runtime/libpq.dll").Hash.ToLowerInvariant() -ne $pkg.dllSHA256) { throw 'Unexpected libpq DLL' }
        $data = & "$runtime/php.exe" -n -d "extension_dir=$runtime/ext" -d extension=pgsql -d extension=pdo_pgsql tests/pgsql.php
        if ($LASTEXITCODE -ne 0) { throw "Client test failed for $($pkg.name): $data" }
        $result = $data | ConvertFrom-Json
        if ($result.client -ne '16.16' -or !$result.pgsql_tls -or !$result.pdo_tls) { throw 'Incomplete client result' }
        @{archive=$pkg.name; sha256=$hash; dll=$pkg.dllSHA256; checks=$result}
    }
    @{passed=$true; target=$Target; run=$row.run_id; results=@($results)} | ConvertTo-Json -Depth 5 | Set-Content reports/runtime.json
} finally {
    if (Test-Path "$cluster/postmaster.pid") { & "$pgBin/pg_ctl.exe" stop -D $cluster -m fast -w }
    if (Test-Path $log) { Copy-Item $log reports/postgres.log }
}
