param([string]$Zip, [string]$Dir)
$ErrorActionPreference = 'Stop'
if ((Get-FileHash $Zip).Hash -ne 'dec3fd296f13f478bfdaf51aaf2de4476d2ba2862c02e34bdb49ff169e355711') { throw 'PhpManager release mismatch' }
[IO.Compression.ZipFile]::ExtractToDirectory($Zip,$Dir,$true)
function Add-Timer([string]$File, [string]$Name) {
    $source = [IO.File]::ReadAllText($File)
    $ast = [Management.Automation.Language.Parser]::ParseInput($source,[ref]$null,[ref]$null)
    $func = $ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $Name},$true)
    $block = $func.Body.ProcessBlock ?? $func.Body.EndBlock
    if (!$block.Statements.Count) { throw "Missing $Name" }
    $start = $block.Statements[0].Extent.StartOffset
    $end = $block.Statements[-1].Extent.EndOffset
    $prefix = '$pmStart = [Diagnostics.Stopwatch]::GetTimestamp(); try {' + "`n"
    $suffix = @'
} finally {
    $pmEnd = [Diagnostics.Stopwatch]::GetTimestamp()
    $global:pmTrace.Add(@('__NAME__', $pmStart, $pmEnd))
__EMIT__
}
'@
    $emit = ''
    if ($Name -in 'Add-Extension','Add-Phalcon') {
        $emit = @'
    Write-Host ("PROFILE $extension " + (ConvertTo-Json -InputObject $global:pmTrace -Compress -Depth 4))
    if ($global:pmTrace.Where({ $_[0] -in 'Install-PhpExtension','Enable-PhpExtension','Get-PhpBuiltinExtension','Get-PhpActivatedExtension' })) { throw 'Unexpected inventory or fallback' }
    if ($global:pmTrace.Where({ $_[0] -eq 'Get-PhpExtension' }).Count -ne 1) { throw 'Expected a single DLL inspection' }
    $global:pmTrace.Clear()
'@
    }
    $suffix = $suffix.Replace('__NAME__',$Name).Replace('__EMIT__',$emit)
    $source = $source.Insert($end,"`n$suffix`n").Insert($start,$prefix)
    $errors = $null
    [void][Management.Automation.Language.Parser]::ParseInput($source,[ref]$null,[ref]$errors)
    if ($errors) { throw "$Name - $errors" }
    [IO.File]::WriteAllText($File,$source)
}
$manager = Join-Path $Dir 'PhpManager'
foreach ($cmd in 'Get-PhpExtension','Enable-PhpExtension','Install-PhpExtension') {
    Add-Timer "$manager/public/$cmd.ps1" $cmd
}
foreach ($cmd in 'Get-PhpBuiltinExtension','Get-PhpActivatedExtension','Get-PhpExtensionDetail','Get-PhpIniLine','Set-PhpIniLine','Get-PeclAvailablePackage','Get-PeclPackageVersion','Get-PeclArchiveUrl','Get-FileFromUrlOrCache','Expand-ArchiveWith7Zip','Get-WebResource','Reset-Acl') {
    Add-Timer "$manager/private/$cmd.ps1" $cmd
}
Add-Timer "$manager/private/PhpVersion.ps1" 'FromPath'
Add-Timer "$PWD/action/src/scripts/extensions/add_extensions.ps1" 'Add-Extension'
foreach ($cmd in 'Add-Phalcon','Add-PhalconFromGitHub','Get-PhalconReleaseAssetUrl') {
    Add-Timer "$PWD/action/src/scripts/extensions/phalcon.ps1" $cmd
}
$extensions = "$PWD/action/src/scripts/win32/extensions"
if (Test-Path $extensions) {
    foreach ($cmd in 'Get-LoadedExtension','Get-LocalExtension','Install-RequestedExtension','Enable-LocalExtension') {
        Add-Timer "$extensions/$cmd.ps1" $cmd
    }
    Add-Timer "$PWD/action/src/scripts/win32/downloads/Get-File.ps1" 'Get-File'
} else {
    Add-Timer "$PWD/action/src/scripts/win32.ps1" 'Get-File'
}
$entry = "$PWD/action/src/scripts/win32.ps1"
$src = [IO.File]::ReadAllText($entry)
$src = $src.Insert($src.IndexOf('$ProgressPreference'), '$global:pmTrace = [Collections.Generic.List[object]]::new()' + "`n")
$src += @'

Write-Host "FREQUENCY $([Diagnostics.Stopwatch]::Frequency)"
Write-Host ('PROFILE startup ' + (ConvertTo-Json -InputObject $global:pmTrace -Compress -Depth 4))
$global:pmTrace.Clear()
'@
[IO.File]::WriteAllText($entry,$src)
