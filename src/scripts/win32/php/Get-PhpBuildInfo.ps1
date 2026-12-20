function Get-PhpBuildInfo
{
    <#
    .Synopsis
    Probes the PHP executable with INI loading disabled.

    .Parameter Path
    The directory containing the PHP executable.

    .Outputs
    The PHP version, architecture and thread safety for a recognized build.
    #>
    [OutputType([hashtable])]
    param (
        [string]$Path
    )
    $probe = 'echo PHP_VERSION, " x", PHP_INT_SIZE * 8, " ", (int) PHP_ZTS;'
    $result = & "$Path\php.exe" -n -r $probe 2>$null
    if ($LASTEXITCODE -ne 0 -or $result -isnot [string] -or
        $result -notmatch '^(?<full>(?<series>\d+\.\d+)\.\d+) (?<arch>x\d+) (?<zts>[01])$') {
        return
    }

    return @{
        FullVersion = $Matches.full
        MajorMinorVersion = $Matches.series
        Architecture = $Matches.arch
        ThreadSafe = [bool][int]$Matches.zts
    }
}
