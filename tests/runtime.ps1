param(
    [Parameter(Mandatory)][string] $Series,
    [Parameter(Mandatory)][string] $OutputVersion,
    [string] $ThreadSafety = 'nts',
    [string] $Architecture,
    [switch] $Symbols,
    [switch] $Defaults
)
$ErrorActionPreference = 'Stop'
$dir = Split-Path (Get-Command php.exe).Source
if ($dir -ne 'C:\tools\php') { throw "Unexpected PHP on PATH at $dir" }
if ((Get-Command Get-Php).ModuleName -ne 'PhpManager') { throw 'PhpManager unavailable in next step' }
$build = Get-Php -Path $dir
$actual = php -r 'echo PHP_VERSION;'
if ($LASTEXITCODE -or $actual -isnot [string] -or !$actual.StartsWith("$Series.")) {
    throw "Expected PHP $Series, got $actual"
}
if ($actual -notmatch '^(\d+\.\d+\.\d+)' -or $OutputVersion -ne $build.FullVersion -or
    ($OutputVersion -ne $actual -and $OutputVersion -ne $Matches[1])) {
    throw "Output $OutputVersion, PHP $actual, PhpManager $($build.FullVersion)"
}
$bits = if ($Architecture -eq 'x86' -or [version]$Series -lt [version]'7.0') { 32 } else { 64 }
$ts = [int]($ThreadSafety -in 'ts','zts')
if ((php -r 'echo PHP_INT_SIZE*8, "-", (int) PHP_ZTS;') -ne "$bits-$ts" -or $build.ThreadSafe -ne [bool]$ts) {
    throw "Wrong build for $Series $ThreadSafety"
}
if ($Symbols -and !(Get-ChildItem "$dir\*.pdb" | Where-Object Length)) { throw 'Missing debug symbols' }
if (!(Test-Path -LiteralPath $env:OPENSSL_CONF -PathType Leaf)) { throw 'Missing OPENSSL_CONF' }
if ([version]$Series -lt [version]'5.5') {
    foreach ($name in 'libeay32.dll','ssleay32.dll') {
        if (!(Test-Path "$dir\$name")) { throw "Missing legacy $name" }
    }
}
if ($Defaults) {
    php -r '
        foreach (array("openssl","curl","mbstring","Zend OPcache") as $name) {
            if (!extension_loaded($name)) throw new Exception($name);
        }
        foreach (array("curl.cainfo","openssl.cafile") as $key) {
            $path = ini_get($key);
            if (!is_file($path) || strpos(file_get_contents($path), "BEGIN CERTIFICATE") === false) throw new Exception($key);
        }
        if (ini_get("memory_limit") !== "-1" || date_default_timezone_get() !== "UTC") exit(3);
    '
    if ($LASTEXITCODE) { throw 'Incorrect PHP defaults or CA bundle' }
    if ((& "$dir\printf.exe" '%s' ready) -ne 'ready') { throw 'printf failed' }
}
php -v
if ($LASTEXITCODE) { throw 'PHP failed to start' }
Write-Host "Verified $actual ($bits bit, $ThreadSafety) in $dir"
