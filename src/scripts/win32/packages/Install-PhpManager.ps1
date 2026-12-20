function Install-PhpManager
{
    <#
    .Synopsis
    Loads PhpManager and starts the PHP archive download when needed.

    .Parameter Context
    The Windows PHP setup context returned by New-PhpContext.
    #>
    [OutputType()]
    param (
        $Context
    )
    $downloads = $Context.Downloads
    if ($downloads.Manifest) {
        try {
            $Context.Manifest = $downloads.Manifest.GetAwaiter().GetResult() | ConvertFrom-Json
            if ($downloads.CurrentVersion -ne $Context.Manifest.stable.version) {
                Start-PhpArchive $Context
            }
        } catch {
            Write-Verbose "Could not prefetch the PHP archive: $_"
            $Context.Manifest = $null
        }
    }
    Install-PSPackage PhpManager PhpManager\PhpManager $Context.Config.phpManager Get-Php -Download $downloads.PhpManager
}
