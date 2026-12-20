function Install-PhpFromCache
{
    <#
    .Synopsis
    Installs PHP from a mirrored release archive.

    .Parameter Context
    The Windows PHP setup context returned by New-PhpContext.

    .Parameter Update
    Apply a patch to the existing installation and preserve its configuration.
    #>
    [OutputType()]
    param (
        $Context,
        [switch]$Update
    )
    $php_dir = $Context.PhpDir
    $downloads = $Context.Downloads
    $asset = Get-PhpReleaseAsset -Context $Context -Type php
    $url = "$($Context.Builder)/releases/download/php$($Context.Version)/$asset"
    $archive = Join-Path $php_dir $asset
    if ($downloads -and -not $downloads.Archive) {
        Start-PhpArchive $Context
    }
    Get-File -Url $url -FallbackUrl "$($Context.Config.phpWindows)/releases/archives/$asset" -OutFile $archive -Download $downloads.Archive
    if (-not $Update) {
        Set-PhpDownloadCache -Path $php_dir CurrentUser
    }
    if ($downloads) {
        try {
            Install-PhpArchive $Context $archive $Context.Manifest.stable.version -Update:$Update
            if (-not $Update) {
                Copy-Item -Path $php_dir\php.ini-production -Destination $php_dir\php.ini -Force -ErrorAction Stop
            }
            return
        } catch {
            if ($Update) {
                throw
            }
            # PhpManager can install a missing VC runtime using the same cached archive.
            Write-Verbose "Falling back to PhpManager: $_"
        }
    }
    $php_manager = Get-Module PhpManager
    & $php_manager {
        param (
            $url,
            $path
        )
        $php_version = Get-PhpVersionFromUrl -Url $url -ReleaseState Release
        Install-PhpFromUrl -Url $url -Path $path -PhpVersion $php_version -InstallVCRedist $true
    } $url $php_dir
    $ini_path = "$php_dir\php.ini"
    Copy-Item -Path $php_dir\php.ini-production -Destination $ini_path -Force
    Set-PhpIniKey -Key date.timezone -Value UTC -Path $ini_path
    Set-PhpIniKey -Key default_charset -Value UTF-8 -Path $ini_path
    Set-PhpIniKey -Key extension_dir -Value $Context.ExtDir -Path $ini_path
}
