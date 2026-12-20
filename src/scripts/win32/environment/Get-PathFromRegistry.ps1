function Get-PathFromRegistry
{
    <#
    .Synopsis
    Rebuilds PATH from the user and machine environment settings.
    #>
    [OutputType()]
    param (
    )
    $env:Path = [System.Environment]::GetEnvironmentVariable("Path", "User") + ";" +
        [System.Environment]::GetEnvironmentVariable("Path", "Machine")
    Add-ToProfile $current_profile 'Get-PathFromRegistry' 'Function Get-PathFromRegistry { $env:Path = [System.Environment]::GetEnvironmentVariable("Path", "User") + ";" + [System.Environment]::GetEnvironmentVariable("Path", "Machine") }; Get-PathFromRegistry'
}
