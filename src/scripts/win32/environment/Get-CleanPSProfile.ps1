function Get-CleanPSProfile
{
    <#
    .Synopsis
    Resets the setup profile and loads it from the user's PowerShell profile.
    #>
    [OutputType()]
    param (
    )
    if (-not(Test-Path -LiteralPath $profile)) {
        New-Item -Path $profile -ItemType "file" -Force > $null 2>&1
    }
    Set-Content $current_profile -Value ''
    Add-ToProfile $profile $current_profile.replace('\', '\\') ". $current_profile"
}
