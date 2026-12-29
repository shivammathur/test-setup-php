param([string]$Source = './setup-php')
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$downloads = Join-Path $Source 'src/scripts/win32/downloads'
. "$downloads/Get-File.ps1"
. "$downloads/Get-BlackfireBinary.ps1"
$server = Start-Process node -ArgumentList requests.cjs -NoNewWindow -PassThru
try {
  for ($i=0; $i -lt 100 -and !(Test-Path port.txt); $i++) { Start-Sleep -Milliseconds 100 }
  $base = "http://127.0.0.1:$(Get-Content port.txt)"
  $resolver = Get-Content "$downloads/Get-BlackfireVersion.ps1" -Raw
  . ([scriptblock]::Create($resolver.Replace('https://blackfire.io/api/v1/releases', "$base/releases")))
  if ((Get-File -Url "$base/default").Content -ne 'complete') { throw 'Default lookup failed' }
  if ((Get-BlackfireVersion -PhpVersion 83) -ne '1.2.3') { throw 'Version lookup failed' }
  $dest = Join-Path (Get-Location).Path 'blackfire.dll'
  Get-BlackfireBinary -Url "$base/binary" -OutFile $dest
  if ((Get-Content $dest -Raw) -ne 'complete') { throw 'Bad binary' }
  $failed = $false
  try { Get-BlackfireBinary -Url "$base/down" -OutFile $dest }
  catch { $failed = $_.Exception.Message -like '*Failed to download*' }
  if (!$failed -or (Get-Content $dest -Raw) -ne 'complete' -or (Get-ChildItem "$dest.*")) { throw 'Bad cleanup' }
  $calls = Get-Content requests.log | ConvertFrom-Json
  foreach ($url in '/default','/releases','/binary','/down') {
    $times = @($calls | Where-Object url -eq $url | ForEach-Object time)
    if ($times.Count -ne 3) { throw "Wrong number of requests to $url" }
    $first = $times[1] - $times[0]
    $second = $times[2] - $times[1]
    "$url retry intervals in ms = $first, $second"
    if ($url -eq '/default') {
      if ($first -ge 4000 -or $second -ge 4000) { throw 'Unexpected default delay' }
    } elseif ($first -lt 4950 -or $second -lt 4950) { throw "Missing retry delay for $url" }
  }
  'Third attempt recovery and partial file cleanup passed'
} finally {
  Stop-Process -Id $server.Id -ErrorAction SilentlyContinue
}
