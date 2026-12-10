param([string]$Phase)
$ErrorActionPreference = 'Stop'
$phpDir = Split-Path (Get-Command php).Source
$phpVersion = (& php -r 'echo PHP_MAJOR_VERSION, ".", PHP_MINOR_VERSION;')
if ($Phase -eq 'runtime') {
  if ([version]$phpVersion -lt [version]'5.5') {
    Get-ChildItem C:\tools -Filter VcRedist.psm1 -Recurse | Select-Object -First 1 | ForEach-Object { Import-Module $_.FullName }
    $vc = Get-VcList -Export All | Where-Object { $_.Release -eq '2008' -and $_.Architecture -eq 'x86' }
    $vc | Save-VcRedist -Path $env:RUNNER_TEMP
    $vc | Install-VcRedist -Path $env:RUNNER_TEMP
  }
  exit 0
}
$report = Get-Content results/after-runtime/report.json -Raw | ConvertFrom-Json
if ($report.ok) { Write-Host 'No coder repair required'; exit 0 }
if (-not $report.loaded) { Write-Host 'Imagick did not load; cannot determine its ImageMagick dependency'; exit 0 }
$imVersion = [regex]::Match($report.imagemagick.versionString, 'ImageMagick ([0-9.]+-[0-9]+)').Groups[1].Value
$arch = if ((& php -r 'echo PHP_INT_SIZE;') -eq '4') { 'x86' } else { 'x64' }
$vc = switch -Regex ($phpVersion) { '^5\.[34]$' { 'vc9' }; '^5\.[56]$' { 'vc11' }; '^7\.[01]$' { 'vc14' }; '^7\.[234]$' { 'vc15' }; '^8\.[0123]$' { 'vs16' }; default { 'vs17' } }
$name = "ImageMagick-$imVersion-$vc-$arch.zip"
$url = "https://downloads.php.net/~windows/pecl/deps/$name"
try { Invoke-WebRequest $url -OutFile "$env:RUNNER_TEMP/imagick-deps.zip" } catch {
  $url = "https://downloads.php.net/~windows/pecl/deps/archives/$name"
  Invoke-WebRequest $url -OutFile "$env:RUNNER_TEMP/imagick-deps.zip"
}
$url | Set-Content results/dependency-url.txt
Expand-Archive "$env:RUNNER_TEMP/imagick-deps.zip" "$env:RUNNER_TEMP/imagick-deps" -Force
Get-ChildItem "$env:RUNNER_TEMP/imagick-deps" -Filter *.dll -Recurse | Copy-Item -Destination $phpDir -Force
