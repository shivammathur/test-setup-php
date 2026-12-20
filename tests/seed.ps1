param([ValidateSet('x64','x86')][string]$Architecture)
$ErrorActionPreference = 'Stop'
$dir = 'C:\tools\php'
$file = "php-8.4.1-nts-Win32-vs17-$Architecture.zip"
$archive = Join-Path $env:RUNNER_TEMP $file
Invoke-WebRequest "https://downloads.php.net/~windows/releases/archives/$file" -OutFile $archive
$hashes = @{
    x64 = 'b18be6c66ce97d9eca6b1a8c10f3fb379b7b0a1d24533b5ecc52fac7d4df25f7'
    x86 = 'd0cc4c969727cd31ac9bdd6c802217f8676ebc00e6d9464a5c969b94c0caa6aa'
}
if ((Get-FileHash $archive).Hash -ne $hashes[$Architecture]) {
    throw "Wrong fixture $file"
}
if (Test-Path $dir) { Rename-Item $dir original-php }
[IO.Compression.ZipFile]::ExtractToDirectory($archive, $dir)
Copy-Item "$dir\php.ini-production" "$dir\php.ini"
Add-Content "$dir\php.ini" 'precision=13'
Set-Content "$dir\local.txt" 'keep'
if ((& "$dir\php.exe" -n -r 'echo PHP_VERSION;') -ne '8.4.1') { throw 'Seed failed' }
