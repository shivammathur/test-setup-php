$ErrorActionPreference = 'Stop'
New-Item -ItemType Directory -Path results -Force > $null
$base = 'https://pecl.php.net/rest/r/protobuf/allreleases.xml'
$default = Invoke-WebRequest -Uri $base
$fresh = Invoke-WebRequest -Uri ($base + '?php86_smoke=' + $env:GITHUB_RUN_ID)
$default.Content | Set-Content results/pecl-default.xml
$fresh.Content | Set-Content results/pecl-fresh.xml
if ($fresh.Content -notmatch '<v>5\.37\.0</v>') { throw 'Fresh PECL metadata does not contain protobuf 5.37.0' }
@{
    scope = 'Validation only: bypass the stale PECL CDN index'
    ordinary_install_run = 48427609776
    default_has_5_37_0 = ($default.Content -match '<v>5\.37\.0</v>')
    refreshed_has_5_37_0 = ($fresh.Content -match '<v>5\.37\.0</v>')
    default_last_modified = $default.Headers['Last-Modified']
    fresh_last_modified = $fresh.Headers['Last-Modified']
} | ConvertTo-Json | Set-Content results/metadata-refresh.json
$module = Get-Module PhpManager
if (-not $module) { throw 'PhpManager was not loaded by the setup-php profile' }
$file = Join-Path (Split-Path $module.Path) 'private/Get-PeclPackageVersion.ps1'
$content = Get-Content -LiteralPath $file -Raw
$before = '"r/$handleLC/allreleases.xml"'
$after = '"r/$handleLC/allreleases.xml?php86_smoke=$env:GITHUB_RUN_ID"'
if (-not $content.Contains($before)) { throw 'Unexpected PhpManager release lookup implementation' }
$content.Replace($before, $after) | Set-Content -LiteralPath $file -Encoding utf8 -NoNewline
