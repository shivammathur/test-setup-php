$ErrorActionPreference = 'Stop'
$zip = "$env:RUNNER_TEMP\PhpManager.zip"
Invoke-WebRequest 'https://github.com/mlocati/powershell-phpmanager/releases/download/1.36.2/PhpManager.zip' -OutFile $zip
if ((Get-FileHash $zip).Hash -ne 'dec3fd296f13f478bfdaf51aaf2de4476d2ba2862c02e34bdb49ff169e355711') {
    throw 'Unexpected PhpManager archive'
}
[IO.Compression.ZipFile]::ExtractToDirectory($zip, 'C:\tools\php', $true)

# Observe arguments at the start of each process block. Leave all responses and DLLs untouched.
$probes = @{
    'public/Install-PhpExtension' = 'install|$Extension|$Version|$MinimumStability|$MaximumStability'
    'private/Get-PeclPackageVersion' = 'query|$Handle|$Version|$MinimumStability|$MaximumStability'
    'private/Get-WebResource' = 'web|$Uri'
    'private/Get-FileFromUrlOrCache' = 'archive|$Url'
}
foreach ($name in $probes.Keys) {
    $file = "C:\tools\php\PhpManager\$name.ps1"
    $source = [IO.File]::ReadAllText($file)
    $marker = 'process {'
    if (!$source.Contains($marker)) { throw "Cannot trace $name" }
    $probe = '[IO.File]::AppendAllText("$env:RUNNER_TEMP\pecl.log", "' + $probes[$name] + '" + [Environment]::NewLine)'
    [IO.File]::WriteAllText($file, $source.Replace($marker, "$marker`n$probe`n"))
}
