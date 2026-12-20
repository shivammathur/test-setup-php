function Add-PhpConfig
{
    <#
    .Synopsis
    Applies the selected INI template and version-specific PHP settings.

    .Parameter Context
    The Windows PHP setup context returned by New-PhpContext.

    .Parameter CAPath
    The path to the verified CA bundle, if available.
    #>
    [OutputType()]
    param (
        $Context,
        [string]$CAPath
    )
    $ini = $Context.Ini
    $php_dir = $Context.PhpDir
    $ext_dir = $Context.ExtDir
    $current = Get-Content -Path $php_dir\php.ini-current -ErrorAction SilentlyContinue
    if ($ini -eq 'development' -or ($ini -eq 'production' -and $current -and $current -ne 'production')) {
        Copy-Item -Path $php_dir\php.ini-$ini -Destination $php_dir\php.ini -Force
    } elseif ($ini -eq 'none') {
        Set-Content -Path $php_dir\php.ini -Value ''
    }
    Set-Content -Path $php_dir\php.ini-current -Value $ini
    $ini_config_dir = Join-Path $Context.Source "configs\ini"
    $ini_files = @("$ini_config_dir\php.ini")
    foreach ($file in $Context.Config.ini.PSObject.Properties) {
        if ([version]$Context.Version -ge [version]$file.Value) {
            $ini_files += Join-Path $ini_config_dir $file.Name
        }
    }
    $settings = @(Get-Content -LiteralPath $ini_files)
    $settings += "extension_dir=$ext_dir"
    if ($CAPath) {
        $settings += "curl.cainfo=$CAPath", "openssl.cafile=$CAPath"
    }
    Add-Content -LiteralPath "$php_dir\php.ini" -Value $settings -ErrorAction Stop
}
