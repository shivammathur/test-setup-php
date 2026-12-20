function Initialize-PhpExtensions
{
    <#
    .Synopsis
    Enables the default shared extensions for the selected PHP build.

    .Description
    Remove a stale optional DLL when the selected PHP build already provides the module.

    .Parameter Context
    The Windows PHP setup context returned by New-PhpContext.
    #>
    [OutputType()]
    param (
        $Context
    )
    $release = [version]$Context.Version
    $legacy = $Context.Config.legacyOpenSSL
    if ($release -lt [version]$legacy.before) {
        foreach ($file in $legacy.files) {
            Get-File -Url "$($Context.Builder)/releases/download/$($legacy.release)/$file" -OutFile "$($Context.PhpDir)\$file"
        }
    }

    $shared = @($Context.Config.defaultExtensions)
    foreach ($name in $Context.Config.optionalExtensions) {
        $path = Join-Path $Context.ExtDir "php_$name.dll"
        if (-not [IO.File]::Exists($path)) {
            continue
        }
        # After a PHP upgrade a builtin module may still have a stale DLL on disk.
        if (Get-LoadedExtension $name -NoIni) {
            Remove-Item -LiteralPath $path -Force
        } else {
            $shared += $name
        }
    }
    if ($shared.Count) {
        Enable-LocalExtension -Extension $shared -IfAvailable
    }
}
