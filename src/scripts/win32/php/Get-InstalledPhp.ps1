function Get-InstalledPhp
{
    <#
    .Synopsis
    Identifies the existing PHP build without loading a previous installation's INI file.

    .Parameter Context
    The Windows PHP setup context returned by New-PhpContext.

    .Outputs
    The detected build information, if PHP can run.
    #>
    [OutputType([object])]
    param (
        $Context
    )
    if (-not (Test-Path -LiteralPath "$($Context.PhpDir)\php.exe" -PathType Leaf)) {
        return
    }
    if ($Context.Downloads) {
        try {
            $build = Get-PhpBuildInfo $Context.PhpDir
            if ($build) {
                return $build
            }
        } catch {
            Write-Verbose "Falling back to PhpManager for build detection: $_"
        }
    }
    $path = Join-Path $Context.PhpDir 'php.ini'
    $backup = $null
    if ([IO.File]::Exists($path)) {
        $backup = Join-Path $Context.PhpDir ([IO.Path]::GetRandomFileName())
        [IO.File]::Move($path, $backup)
    }
    try {
        Get-Php -Path $Context.PhpDir -ErrorAction Stop 2>$null 3>$null
    } catch {
        Write-Verbose "Unable to probe the installed PHP build: $_"
    } finally {
        if ($backup) {
            [IO.File]::Move($backup, $path)
        }
    }
}
