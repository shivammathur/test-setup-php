$ErrorActionPreference = 'Stop'
$test = $env:SPEC | ConvertFrom-Json
$name = $test.input.Split('-')[0]
$version = $test.version
$log = Get-Content "$env:RUNNER_TEMP\pecl.log"
$log | Where-Object { $_ -match "^(query|install)\|$name\||/pecl/(releases|snaps)/$name/" }

$expect = if ($version) { "$name=$version" } else { $name }
php tests/extensions.php $expect
if ($LASTEXITCODE) { throw 'PHP did not load the expected extension' }
$actual = php -r 'echo PHP_VERSION, " ", $argv[1], " ", phpversion($argv[1]);' -- $name
Write-Host "LOADED $actual"
if ($LASTEXITCODE -or $actual -notlike "$($test.php).* $name ?*") { throw 'Unexpected PHP runtime' }

$max = $test.max ?? 'stable'
$filters = "$name|$($test.pin)|$($test.min)|$max"
if ($name -eq 'xdebug') {
    # Xdebug has a dedicated download resolver in PhpManager.
    if ($log -notcontains "install|$filters") { throw "Missing Xdebug request $filters" }
    return
}
if ($log -notcontains "query|$filters") { throw "Missing PECL request $filters" }

$source = $test.source ?? 'releases'
$ts = if ($test.mode -eq 'ts') { 'ts' } else { 'nts' }
$arch = if ($test.php -like '5.*') { 'x86' } else { 'x64' }
$zip = "archive|*/pecl/$source/$name/$version/php_$name-$version-$($test.php)-$ts-*-$arch.zip"
if (!($log -like $zip)) { throw "No matching archive for $zip" }

# Require every newer candidate to be tried in order, including misses.
$versions = @($version)
if ($name -eq 'pcov') {
    $versions = 12..6 | ForEach-Object { "1.0.$_" }
} elseif ($name -eq 'msgpack' -and $test.php -like '5.*') {
    $versions = '3.0.1 3.0.0 3.0.0RC1 2.2.0 2.2.0RC2 2.2.0RC1 2.1.2 2.1.1 2.1.0 2.1.0beta1 2.0.3 2.0.2 2.0.1 2.0.0 0.5.7'.Split()
}
$wanted = foreach ($v in $versions) {
    "releases/$name/$v/"
    if ($test.min -ne 'stable' -and ($v -ne $version -or $source -eq 'snaps')) {
        "snaps/$name/$v/"
    }
}
$visited = $log -match "^web\|.*/pecl/(releases|snaps)/$name/[^/]+/$" -replace '^web\|.*/pecl/', ''
if (($visited -join ',') -ne ($wanted -join ',')) { throw "Expected lookup order $wanted" }
Write-Host "VERIFIED $filters $source $version $ts $arch $(@($visited).Count) directories"
