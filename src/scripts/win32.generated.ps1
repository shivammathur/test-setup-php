# Generated from src/scripts/win32 by npm run bundle:win32. Edit the source functions.

function Add-Log
{
    <#
    .Synopsis
    Writes a setup result to the success stream.

    .Parameter mark
    The status symbol for the result.

    .Parameter subject
    The component being set up.

    .Parameter message
    The result to display.

    .Outputs
    The formatted status line.
    #>
    [OutputType([string])]
    param (
        $mark,
        $subject,
        $message
    )
    $color = if ($mark -eq $tick) {
        32
    } else {
        31
    }
    "`e[${color};1m$mark `e[0m`e[34;1m$subject `e[0m`e[90;1m$message `e[0m"
    if ($mark -ne $tick -and $env:fail_fast -eq 'true') {
        Write-Error $message -ErrorAction Stop
    }
}

function Invoke-WithoutTrace
{
    <#
    .Synopsis
    Runs a script block with PowerShell tracing temporarily disabled.

    .Parameter Script
    The code to run. Expand sensitive values inside this block.

    .Outputs
    Any output from the script block.
    #>
    [OutputType([object])]
    param (
        [scriptblock]$Script
    )
    Set-PSDebug -Off
    $previous_trace = $setup_php_trace
    $setup_php_trace = 0
    try {
        & $Script
    } finally {
        Set-PSDebug -Trace $previous_trace
    }
}

function Set-Output
{
    <#
    .Synopsis
    Sets a GitHub Actions step output.

    .Parameter output
    The output name.

    .Parameter value
    The value to publish.
    #>
    [OutputType()]
    param (
        [Parameter(Mandatory = $true, Position = 0)]
        [ValidateNotNull()]
        [ValidateLength(1, [int]::MaxValue)]
        [string]$output,
        [Parameter(Mandatory = $true, Position = 1)]
        [ValidateNotNull()]
        [ValidateLength(1, [int]::MaxValue)]
        [string]$value
    )
    if ($env:GITHUB_ACTIONS -eq 'true') {
        Add-Content "$output=$value" -Path $env:GITHUB_OUTPUT -Encoding utf8
    }
}

function Step-Log
{
    <#
    .Synopsis
    Formats a heading for a setup step.

    .Parameter message
    The step title.

    .Outputs
    The formatted heading.
    #>
    [OutputType([string])]
    param (
        $message
    )
    "`n`e[90;1m==> `e[0m`e[37;1m$message `e[0m"
}

function Add-OpenSSLConf
{
    <#
    .Synopsis
    Sets the OpenSSL configuration path for the current user and subsequent workflow steps.
    #>
    [OutputType()]
    param (
    )
    try {
        if ([IO.File]::Exists($env:OPENSSL_CONF)) {
            Set-OpenSSLConf -Path $env:OPENSSL_CONF -Target User
        } else {
            Set-OpenSSLConf -Target User
        }
    } catch {
        New-Item $php_dir\extras\openssl.cnf -Type File -Force > $null 2>&1
        Set-OpenSSLConf -Path $php_dir\extras\openssl.cnf -Target User
    }
    Add-Env -EnvName OPENSSL_CONF -EnvValue $env:OPENSSL_CONF
}

function Add-PhpCAInfo
{
    <#
    .Synopsis
    Updates the PHP certificate bundle through PhpManager.

    .Description
    If the cURL download fails, use certificates from the current user's certificate store.
    #>
    [OutputType()]
    param (
    )
    try {
        Update-PhpCAInfo -Path $php_dir -Source Curl
    } catch {
        Add-Log $cross PHP "Could not fetch CA certificate bundle from Curl"
        Update-PhpCAInfo -Path $php_dir -Source CurrentUser
    }
}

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

function Get-File
{
    <#
    .Synopsis
    Downloads a resource, reusing a prefetched response when available.

    .Parameter Url
    The primary download URL.

    .Parameter FallbackUrl
    The URL to try if all primary attempts fail.

    .Parameter OutFile
    The destination file.

    .Parameter Retries
    The maximum number of attempts at the primary URL.

    .Parameter TimeoutSec
    The timeout in seconds for each request.

    .Parameter Download
    A pending download of the resource as a byte array.

    .Outputs
    The web response when no output file is specified.
    #>
    [OutputType([object])]
    param (
        [string]$Url,
        [string]$FallbackUrl,
        [string]$OutFile = '',
        [int]$Retries = 3,
        [int]$TimeoutSec = 0,
        $Download
    )
    if ($Download) {
        try {
            [IO.File]::WriteAllBytes($OutFile, $Download.GetAwaiter().GetResult())
            return
        } catch {
            Write-Verbose "Prefetch failed, retrying $Url"
        }
    }

    for ($i = 0; $i -lt $Retries; $i++) {
        try {
            if ($OutFile -ne '') {
                Invoke-WebRequest -Uri $Url -OutFile $OutFile -TimeoutSec $TimeoutSec
            } else {
                Invoke-WebRequest -Uri $Url -TimeoutSec $TimeoutSec
            }
            break
        } catch {
            if ($i -eq ($Retries - 1)) {
                if ($FallbackUrl) {
                    try {
                        if ($OutFile -ne '') {
                            Invoke-WebRequest -Uri $FallbackUrl -OutFile $OutFile -TimeoutSec $TimeoutSec
                        } else {
                            Invoke-WebRequest -Uri $FallbackUrl -TimeoutSec $TimeoutSec
                        }
                    } catch {
                        throw "Failed to download the assets from $Url and $FallbackUrl"
                    }
                } else {
                    throw "Failed to download the assets from $Url"
                }
            }
        }
    }
}

function Get-PhpReleaseAsset
{
    <#
    .Synopsis
    Looks up an archive in the PHP release manifest.

    .Parameter Context
    The Windows PHP setup context returned by New-PhpContext.

    .Parameter Type
    The kind of archive to select.

    .Parameter Stability
    The release channel in the manifest.

    .Outputs
    The archive filename for the requested build.
    #>
    [OutputType([string])]
    param (
        $Context,
        [ValidateSet('php', 'debug')]
        [string]$Type,
        [ValidateSet('stable', 'dev')]
        [string]$Stability = 'stable'
    )
    if ($null -eq $Context.Manifest) {
        $Context.Manifest = Invoke-RestMethod "$($Context.Builder)/releases/download/php$($Context.Version)/manifest.json"
    }
    $thread_safety = if ($Context.ThreadSafe) {
        'ts'
    } else {
        'nts'
    }
    $asset = $Context.Manifest.$Stability.$Type.$thread_safety.($Context.Architecture)
    if ($null -eq $asset) {
        throw "Asset not found in the php$($Context.Version) release manifest"
    }
    return $asset
}

function Receive-PhpCAInfo
{
    <#
    .Synopsis
    Verifies and saves the prefetched CA bundle.

    .Parameter Context
    The Windows PHP setup context returned by New-PhpContext.

    .Outputs
    The saved file path if verification succeeds.
    #>
    [OutputType([string])]
    param (
        $Context
    )
    $ca = $Context.Downloads.CA
    if (-not $ca) {
        return
    }
    try {
        $bytes = $ca.Bundle.GetAwaiter().GetResult()
        $checksum = $ca.Checksum.GetAwaiter().GetResult()
        $stream = [IO.MemoryStream]::new($bytes, $false)
        try {
            $hash = Get-FileHash -InputStream $stream -Algorithm $ca.Algorithm -ErrorAction Stop
        } finally {
            $stream.Dispose()
        }
        if (-not $bytes.Length -or ($checksum -split '\s+')[0] -ne $hash.Hash) {
            throw 'CA bundle checksum mismatch'
        }
        $path = Join-Path $Context.PhpDir $Context.Config.caFile
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($path))
        [IO.File]::WriteAllBytes($path, $bytes)
        return $path
    } catch {
        Write-Verbose "Retrying CA setup with PhpManager: $_"
    }
}

function Start-PhpArchive
{
    <#
    .Synopsis
    Checks the archive name against the requested build and starts the download.

    .Parameter Context
    The Windows PHP setup context returned by New-PhpContext.
    #>
    [OutputType()]
    param (
        $Context
    )
    $asset = Get-PhpReleaseAsset -Context $Context -Type php
    $release = $Context.Manifest.stable.version
    if ($asset -notmatch '^php-(?<release>\d+\.\d+\.\d+)(?<nts>-nts)?-Win32-v[sc]\d+-(?<arch>x\d+)\.zip$' -or
        $Matches.release -ne $release -or -not $release.StartsWith("$($Context.Version).") -or
        $Matches.arch -ne $Context.Architecture -or [bool]$Matches.nts -eq $Context.ThreadSafe) {
        throw 'Unexpected Windows PHP release'
    }
    $url = "$($Context.Builder)/releases/download/php$($Context.Version)/$asset"
    $Context.Downloads.Archive = $Context.Downloads.Client.GetByteArrayAsync($url)
}

function Start-PhpCAInfo
{
    <#
    .Synopsis
    Starts downloading the CA bundle and checksum using PhpManager's certificate settings.

    .Parameter Context
    The Windows PHP setup context returned by New-PhpContext.
    #>
    [OutputType()]
    param (
        $Context
    )
    $downloads = $Context.Downloads
    if (-not $downloads) {
        return
    }
    try {
        $source = & (Get-Module PhpManager) {
            @{
                Url = $script:CACERT_PEM_URL
                Checksum = $script:CACERT_CHECKSUM_URL
                Algorithm = $script:CACERT_CHECKSUM_ALGORITHM
            }
        }
        if (-not $source.Url -or -not $source.Checksum -or -not $source.Algorithm) {
            return
        }
        $downloads.CA = @{
            Bundle = $downloads.Client.GetByteArrayAsync($source.Url)
            Checksum = $downloads.Client.GetStringAsync($source.Checksum)
            Algorithm = $source.Algorithm
        }
    } catch {
        Write-Verbose "Could not prefetch CA certificates: $_"
    }
}

function Start-PhpDownloads
{
    <#
    .Synopsis
    Starts independent downloads while the runner is being configured.

    .Parameter Context
    The Windows PHP setup context returned by New-PhpContext.

    .Parameter ToolUrls
    The resolved tool URLs to prefetch.
    #>
    [OutputType()]
    param (
        $Context,
        [string[]]$ToolUrls
    )
    if ($Context.Architecture -ne 'x64' -or $Context.ThreadSafe -or $Context.Debug -or
        $Context.Version -eq 'pre' -or $Context.Nightly -or
        [version]$Context.Version -lt [version]$Context.Config.minimumDirectInstall) {
        return
    }

    $client = [Net.Http.HttpClient]::new()
    $Context.Downloads = @{
        Client = $client
        Tools = [hashtable]::new([StringComparer]::Ordinal)
    }
    $requests = $Context.Downloads
    $client.DefaultRequestHeaders.UserAgent.ParseAdd($tool_user_agent)
    $client.Timeout = [TimeSpan]::FromSeconds($Context.Config.prefetchTimeoutSeconds)
    if (-not (Test-Path -LiteralPath "$($Context.BinDir)\PhpManager\PhpManager.psm1" -PathType Leaf)) {
        $requests.PhpManager = $client.GetByteArrayAsync($Context.Config.phpManager)
    }
    foreach ($url in $ToolUrls) {
        if (-not $requests.Tools.ContainsKey($url)) {
            $requests.Tools[$url] = $client.GetByteArrayAsync($url)
        }
    }

    # File metadata is only a prefetch hint. Probe the executable before choosing a build.
    $current = (Get-Item "$($Context.PhpDir)\php.exe" -ErrorAction SilentlyContinue).VersionInfo
    if ("$($current.FileMajorPart).$($current.FileMinorPart)" -eq $Context.Version) {
        if (-not $Context.Update) {
            return
        }
        $requests.CurrentVersion = "$($Context.Version).$($current.FileBuildPart)"
        $requests.Releases = $client.GetStringAsync("$($Context.Config.phpWindows)/releases/releases.json")
    }
    $requests.Manifest = $client.GetStringAsync("$($Context.Builder)/releases/download/php$($Context.Version)/manifest.json")
}

function Stop-PhpDownloads
{
    <#
    .Synopsis
    Disposes of the download client and clears pending requests from the setup context.

    .Parameter Context
    The Windows PHP setup context returned by New-PhpContext.
    #>
    [OutputType()]
    param (
        $Context
    )
    if ($Context.Downloads) {
        $Context.Downloads.Client.Dispose()
        $Context.Downloads = $null
    }
}

function Add-Env
{
    <#
    .Synopsis
    Sets an environment variable for subsequent workflow steps or the current user.

    .Parameter EnvName
    The variable name.

    .Parameter EnvValue
    The value to assign.
    #>
    [OutputType()]
    param (
        [string]$EnvName,
        [string]$EnvValue
    )
    if ($env:GITHUB_ENV) {
        Add-Content "$EnvName=$EnvValue" -Path $env:GITHUB_ENV -Encoding utf8
    } else {
        Set-ItemProperty -Path 'hkcu:\Environment' -Name $EnvName -Value $EnvValue
        Add-ToProfile $current_profile $EnvName "`$env:$EnvName=`"$EnvValue`""
    }
}

function Add-EnvPATH
{
    <#
    .Synopsis
    Imports environment variable assignments from a file.

    .Parameter EnvPATH
    The file containing one assignment per line.
    #>
    [OutputType()]
    param (
        [string]$EnvPATH
    )
    if (-not(Test-Path $EnvPATH)) {
        return
    }
    $env_file = $env:GITHUB_ENV
    $env_data = Get-Content -Path $EnvPATH
    if (-not($env:GITHUB_ENV)) {
        $env_file = $current_profile
        $env_data = $env_data | ForEach-Object { '$env:' + $_ }
    }
    $env_data | Add-Content -Path $env_file -Encoding utf8
}

function Add-Path
{
    <#
    .Synopsis
    Adds a directory to PATH.

    .Parameter PathItem
    The directory to add.

    .Parameter Force
    Add the directory even if it is already on PATH.
    #>
    [OutputType()]
    param (
        [string]$PathItem,
        [switch]$Force
    )
    if (-not($Force) -and "$env:PATH;".contains("$PathItem;")) {
        return
    }
    if ($env:GITHUB_PATH) {
        Add-Content $PathItem -Path $env:GITHUB_PATH -Encoding utf8
        $env:PATH += "$PathItem;"
    } else {
        $newPath = (Get-ItemProperty -Path 'hkcu:\Environment' -Name PATH).Path.replace("$PathItem;", '')
        $newPath = $PathItem + ';' + $newPath
        Set-ItemProperty -Path 'hkcu:\Environment' -Name Path -Value $newPath
        Get-PathFromRegistry
    }
}

function Add-ToProfile
{
    <#
    .Synopsis
    Appends a line to a PowerShell profile if the search pattern is absent.

    .Parameter input_profile
    The profile to update.

    .Parameter search
    The pattern to look for in the profile.

    .Parameter value
    The line to append.
    #>
    [OutputType()]
    param (
        [Parameter(Mandatory = $true, Position = 0)]
        [ValidateNotNull()]
        [ValidateLength(1, [int]::MaxValue)]
        [string]$input_profile,
        [Parameter(Mandatory = $true, Position = 1)]
        [ValidateNotNull()]
        [ValidateLength(1, [int]::MaxValue)]
        [string]$search,
        [Parameter(Mandatory = $true, Position = 2)]
        [ValidateNotNull()]
        [ValidateLength(1, [int]::MaxValue)]
        [string]$value
    )
    if ($null -eq (Get-Content $input_profile | findstr $search)) {
        Add-Content -Path $input_profile -Value $value
    }
}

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

function Initialize-Runner
{
    <#
    .Synopsis
    Prepares the runner directories, environment and PowerShell profile.

    .Parameter Context
    The Windows PHP setup context returned by New-PhpContext.
    #>
    [OutputType()]
    param (
        $Context
    )
    $env:PHPTS = if ($Context.ThreadSafe) {
        ''
    } else {
        '-nts'
    }
    $env:GROUP = if ($env:GITHUB_ACTIONS -eq 'true') {
        '::group::'
    } else {
        ''
    }
    $env:END_GROUP = if ($env:GITHUB_ACTIONS -eq 'true') {
        '::endgroup::'
    } else {
        ''
    }

    if (-not $Context.SelfHosted) {
        if (-not (Test-Path -LiteralPath $Context.Profile)) {
            New-Item $Context.Profile -ItemType File -Force >$null
        }
        Add-Path -PathItem $Context.BinDir -Force
        return
    }

    if ($env:RUNNER -eq 'github') {
        throw 'Runner set as github in self-hosted environment'
    }
    if ($Context.Version -ne 'pre' -and [version]$Context.Version -lt [version]$Context.Config.minimumSelfHosted) {
        throw "PHP $($Context.Version) is not supported on self-hosted runner"
    }
    Get-CleanPSProfile >$null 2>&1
    foreach ($dir in $Context.BinDir, $Context.PhpDir) {
        New-Item $dir -ItemType Directory -Force >$null
        Add-Path -PathItem $dir
    }
    if (-not (Get-Module -ListAvailable -Name VcRedist)) {
        Install-Module -Name VcRedist -Force
    }
    setx PHPROOT $Context.PhpDir >$null
    Add-Env -EnvName RUNNER_TOOL_CACHE -EnvValue $env:TEMP
}

function New-PhpContext
{
    <#
    .Synopsis
    Resolves the Windows setup settings for a PHP installation.

    .Parameter Source
    The source directory containing the setup configuration.

    .Parameter Version
    The requested PHP series or 'pre' to use the installed series.

    .Parameter Ini
    The requested PHP configuration template.

    .Outputs
    The build settings, runner paths and download state.
    #>
    [OutputType([hashtable])]
    param (
        [string]$Source,
        [string]$Version,
        [string]$Ini
    )
    $config = Get-Content "$Source/configs/windows.json" -Raw | ConvertFrom-Json
    $versions = Get-Content "$Source/configs/php-versions.json" -Raw | ConvertFrom-Json
    $selfHosted = -not $env:ImageOS -and -not $env:ImageVersion
    $phpDir = $config.phpRoot
    $binDir = $phpDir
    $profilePath = "$PSHOME\Profile.ps1"
    if ($selfHosted) {
        $phpDir += $Version
        $binDir = $config.binDir
        $profilePath = "$env:TEMP\setup-php.ps1"
    }
    $arch = if ([Environment]::Is64BitOperatingSystem -and
        ($Version -eq 'pre' -or [version]$Version -ge [version]$config.minimumX64)) {
        'x64'
    } else {
        'x86'
    }

    return @{
        Source = $Source
        Config = $config
        Version = $Version
        NightlyVersion = [version]$versions.nightly
        Nightly = $Version -ne 'pre' -and [version]$Version -ge [version]$versions.nightly
        Ini = $Ini
        Architecture = $arch
        ThreadSafe = $env:PHPTS -match '^z?ts$'
        Debug = $env:DEBUG -eq 'true'
        Update = $env:update -ne 'false'
        SelfHosted = $selfHosted
        PhpDir = $phpDir
        BinDir = $binDir
        ExtDir = "$phpDir\ext"
        Profile = $profilePath
        Builder = $config.phpBuilder
        Manifest = $null
        Downloads = $null
    }
}

function Add-ExtensionBatch
{
    <#
    .Synopsis
    Enables a group of extensions in one INI update.

    .Description
    Retry requests individually and in order if the group needs dependency handling or installation.

    .Parameter Extension
    The extension names in request order.

    .Outputs
    A setup result for each requested extension.
    #>
    [OutputType([string])]
    param (
        [string[]]$Extension
    )
    try {
        foreach ($name in $Extension) {
            if ([IO.File]::Exists("$env:TEMP\extdisabled\$name") -or
                [IO.Directory]::Exists("$ext_dir\$name-vc$($installed.VCVersion)-$arch")) {
                throw "Individual setup required for $name"
            }
        }
        Enable-LocalExtension -Extension ($Extension | Select-Object -Unique)
    } catch {
        Write-Verbose "Setting up extensions individually: $_"
        foreach ($name in $Extension) {
            Add-Extension $name
        }
        return
    }
    foreach ($name in $Extension) {
        Add-Log $tick $name 'Enabled'
    }
}

function Enable-CachedExtension
{
    <#
    .Synopsis
    Checks and activates a cached extension DLL.

    .Parameter Extension
    The requested extension name.

    .Parameter Requested
    The requested numeric version or version prefix.

    .Parameter Stability
    The requested release channel.

    .Parameter Cache
    The cached DLL to try.

    .Parameter Dll
    The target DLL path in the extension directory.

    .Parameter Backup
    The previous DLL to restore if activation fails.

    .Outputs
    True if PHP loaded the cached extension.
    #>
    [OutputType([bool])]
    param (
        $Extension,
        $Requested,
        $Stability,
        $Cache,
        $Dll,
        $Backup
    )
    Copy-Item -LiteralPath $Cache -Destination $Dll -Force -ErrorAction Stop
    try {
        $candidate = Get-ExtensionInfo $Dll $Extension
        if (-not $candidate -or -not (Test-ExtensionVersion $candidate.Version $Requested $Stability)) {
            throw 'Incompatible cached DLL'
        }
        Enable-Extension $Extension -Info $candidate
        return $true
    } catch {
        Write-Verbose "Could not enable cached ${Extension}: $_"
        if ($Backup) {
            Copy-Item -LiteralPath $Backup -Destination $Dll -Force -ErrorAction Stop
        } else {
            Remove-Item -LiteralPath $Dll -Force -ErrorAction Stop
        }
        return $false
    }
}

function Enable-LocalExtension
{
    <#
    .Synopsis
    Enables local extensions in the active PHP configuration.

    .Description
    Check only the requested modules and restore the original INI file if activation fails.

    .Parameter Extension
    The extension names to enable.

    .Parameter Info
    Previously inspected DLL metadata for a single extension.

    .Parameter IfAvailable
    Skip missing DLLs and report incompatible ones.
    #>
    [OutputType()]
    param (
        [Parameter(Mandatory = $true)]
        [string[]]$Extension,
        $Info,
        [switch]$IfAvailable
    )
    $names = if ($Info) {
        $Info.Name
    } else {
        $Extension
    }
    $loaded = @(Get-LoadedExtension $names)
    $pending = @(foreach ($name in $names) {
        if ($name -in $loaded) {
            continue
        }
        $module = if ($Info) {
            $Info
        } else {
            Get-LocalExtension $name -FailOnInvalid:$IfAvailable
        }
        if ($module) {
            $module
        } elseif (-not $IfAvailable) {
            throw "No compatible DLL for $name"
        }
    })
    if (-not $pending) {
        return
    }

    $path = $installed.IniPath
    $original = [IO.File]::ReadAllBytes($path)
    $directives = foreach ($module in $pending) {
        $key = if ($module.Type -eq 'Zend') {
            'zend_extension'
        } else {
            'extension'
        }
        "$key=$($module.Filename)"
    }
    try {
        Add-Content -LiteralPath $path -Value (@('') + $directives) -ErrorAction Stop
        $active = @(Get-LoadedExtension $pending.Name)
        foreach ($module in $pending) {
            if ($module.Name -notin $active) {
                throw "PHP failed to load $($module.Filename)"
            }
        }
    } catch {
        [IO.File]::WriteAllBytes($path, $original)
        throw
    }
}

function Get-ExtensionInfo
{
    <#
    .Synopsis
    Checks a single extension DLL against the installed PHP build.

    .Parameter Path
    The path to the DLL.

    .Parameter Extension
    The expected extension name or handle.

    .Outputs
    PhpManager metadata for a compatible DLL.
    #>
    [OutputType([psobject])]
    param (
        [string]$Path,
        [string]$Extension
    )
    try {
        $info = Get-PhpExtension -Path $Path -ErrorAction Stop
    } catch {
        Write-Verbose "Cannot inspect ${Path}: $_"
        return
    }
    if ($info.Handle -ne $Extension -and $info.Name -ne $Extension) {
        return
    }
    if ($info.Architecture -ne $installed.Architecture) {
        return
    }
    if ($info.ApiVersion -and $info.ApiVersion -ne $installed.ApiVersion) {
        return
    }
    if ($null -ne $info.ThreadSafe -and $info.ThreadSafe -ne $installed.ThreadSafe) {
        return
    }
    return $info
}

function Get-LoadedExtension
{
    <#
    .Synopsis
    Checks which of the requested PHP and Zend modules are loaded.

    .Parameter Name
    The module names to check.

    .Parameter NoIni
    Ignore INI files to check for built-in modules.

    .Outputs
    The requested names that PHP reports as loaded.
    #>
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)]
        [string[]]$Name,
        [switch]$NoIni
    )
    $check = 'foreach (array_slice($argv, 2) as $name) {
        if (extension_loaded($name) || extension_loaded($argv[1] . $name)) echo $name, PHP_EOL;
    }'
    $options = @()
    if ($NoIni) {
        $options += '-n'
    }
    $loaded = & "$php_dir\php.exe" @options -r $check -- 'Zend ' @Name 2>$null
    if ($LASTEXITCODE -ne 0) {
        throw 'Could not query loaded PHP extensions'
    }
    $loaded | Where-Object { $_ -in $Name }
}

function Get-LoadedExtensionVersion
{
    <#
    .Synopsis
    Queries PHP for the version of a single loaded extension.

    .Parameter Name
    The name of the module to query.

    .Outputs
    The version if PHP reports one.
    #>
    [OutputType([string])]
    param (
        [string]$Name
    )
    $check = 'echo phpversion($argv[1]);'
    $result = & "$php_dir\php.exe" -r $check -- $Name 2>$null
    if ($LASTEXITCODE -ne 0) {
        throw "Could not query the loaded version of $Name"
    }
    $result | Select-Object -Last 1
}

function Get-LocalExtension
{
    <#
    .Synopsis
    Finds a compatible DLL for a requested extension.

    .Description
    Check the standard filenames before trying versioned and other matching filenames.

    .Parameter Extension
    The extension name or handle.

    .Parameter FailOnInvalid
    Report an error if matching DLLs exist but none are compatible.

    .Outputs
    PhpManager metadata for the first compatible DLL.
    #>
    [OutputType([psobject])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidatePattern('^[a-z0-9_][a-z0-9_-]*$')]
        [string]$Extension,
        [switch]$FailOnInvalid
    )
    $candidate = $null
    foreach ($stem in "php_$Extension", $Extension) {
        $file = Join-Path $ext_dir "$stem.dll"
        if ([IO.File]::Exists($file)) {
            $candidate = $file
            $info = Get-ExtensionInfo $file $Extension
            if ($info) {
                return $info
            }
        }
    }
    $versioned = @()
    $alternatives = @()
    foreach ($stem in "php_$Extension", $Extension) {
        foreach ($file in [IO.Directory]::EnumerateFiles($ext_dir, "$stem*.dll")) {
            $base = [IO.Path]::GetFileNameWithoutExtension($file)
            if ($base -match "^${stem}[-_.]?\d") {
                $versioned += $file
            } elseif ($base -match "^${stem}[-_.]") {
                $alternatives += $file
            }
        }
    }
    foreach ($file in $versioned + $alternatives) {
        $candidate = $file
        $info = Get-ExtensionInfo $file $Extension
        if ($info) {
            return $info
        }
    }
    if ($candidate -and $FailOnInvalid) {
        throw "No compatible DLL for $Extension (found $candidate)"
    }
}

function Install-RequestedExtension
{
    <#
    .Synopsis
    Installs an extension when no compatible local DLL is available.

    .Parameter Extension
    The extension name.

    .Parameter Requested
    The requested version, if pinned.

    .Parameter Stability
    The requested release channel.

    .Parameter Explicit
    Whether the caller specified a version or stability.
    #>
    [OutputType()]
    param (
        $Extension,
        $Requested,
        $Stability,
        $Explicit
    )
    if ($context.Nightly -and $Extension -in (Get-Content "$src\configs\windows_extensions")) {
        Add-ExtensionFromGithub $Extension
        return
    }

    $deps = "$ext_dir\$Extension-vc$($installed.VCVersion)-$arch"
    New-Item $deps -Type Directory -Force >$null
    $params = @{
        Extension = $Extension
        Path = $php_dir
        AdditionalFilesPath = $deps
        NoDependencies = $true
        MinimumStability = $Stability
        MaximumStability = 'stable'
    }
    if ($Stability -eq 'stable') {
        foreach ($rule in $context.Config.minimumStability) {
            if ($version -notmatch $rule.php) {
                continue
            }
            if ($rule.extension -and ($Extension -ne $rule.extension -or $Explicit)) {
                continue
            }
            $params.MinimumStability = $rule.stability
            break
        }
    }
    if ($Requested) {
        $params.Version = $Requested
        $params.MaximumStability = $Stability
    }
    Install-PhpExtension @params
    Set-ExtensionPrerequisites $Extension
}

function Test-ExtensionVersion
{
    <#
    .Synopsis
    Checks an extension version against a numeric pin and release channel.

    .Parameter Actual
    The version reported by PHP or the DLL.

    .Parameter Requested
    The requested numeric version or version prefix.

    .Parameter Stability
    The requested release channel.

    .Outputs
    True if both the version and release channel match.
    #>
    [OutputType([bool])]
    param (
        [string]$Actual,
        [string]$Requested,
        [string]$Stability
    )
    $prefix = [regex]::Escape($Requested)
    if ($Actual -notmatch "^${prefix}(?:\.\d+)*(?:[-_.]?([a-z]+)\d*)?$") {
        return $false
    }
    $channel = $Matches[1]
    if (-not $channel) {
        return $Stability -eq 'stable'
    }
    if ($channel -in 'dev', 'preview') {
        $channel = 'devel'
    }
    return $channel -eq $Stability
}

function Add-Printf
{
    <#
    .Synopsis
    Makes printf available from the tools directory.

    .Parameter Context
    The Windows PHP setup context returned by New-PhpContext.
    #>
    [OutputType()]
    param (
        $Context
    )
    $config = $Context.Config.printf
    $target = Join-Path $Context.BinDir 'printf.exe'
    foreach ($candidate in $config.paths) {
        $path = [Environment]::ExpandEnvironmentVariables($candidate)
        if ([IO.File]::Exists($path)) {
            New-Item -Path $target -ItemType SymbolicLink -Value $path -Force >$null
            return
        }
    }
    $archive = Join-Path $Context.BinDir 'printf.zip'
    Get-File -Url $config.url -OutFile $archive
    Expand-Archive -Path $archive -DestinationPath $Context.BinDir -Force
}

function Install-PSPackage
{
    <#
    .Synopsis
    Loads a PowerShell module from the tools directory or installs it if needed.

    .Parameter package
    The module name.

    .Parameter psm1_path
    The relative module path without the .psm1 extension.

    .Parameter url
    The module archive URL.

    .Parameter cmdlet
    The command used to verify the import.

    .Parameter Download
    A pending download of the module archive.
    #>
    [OutputType()]
    param (
        [Parameter(Mandatory = $true, Position = 0)]
        $package,
        [Parameter(Mandatory = $true, Position = 1)]
        $psm1_path,
        [Parameter(Mandatory = $true, Position = 2)]
        $url,
        [Parameter(Mandatory = $true, Position = 3)]
        $cmdlet,
        $Download
    )
    $module_path = "$bin_dir\$psm1_path.psm1"
    $imported = $false
    try {
        if (-not (Test-Path $module_path -PathType Leaf)) {
            $zip_file = "$bin_dir\$package.zip"
            Get-File -Url $url -OutFile $zip_file -Download $Download
            if ($Download) {
                [IO.Compression.ZipFile]::ExtractToDirectory($zip_file, $bin_dir, $true)
            } else {
                Expand-Archive -Path $zip_file -DestinationPath $bin_dir -Force -ErrorAction Stop
            }
        }
        Import-Module $module_path -ErrorAction Stop
        $imported = $null -ne (Get-Command $cmdlet -ErrorAction SilentlyContinue)
    } catch {
    }
    if ($imported) {
        Add-ToProfile $current_profile "$package-search" "Import-Module $module_path"
    } else {
        Install-Module -Name $package -Force
    }
}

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

function Add-DebugSymbols
{
    <#
    .Synopsis
    Installs the debug symbols for the selected PHP build.

    .Parameter Context
    The Windows PHP setup context returned by New-PhpContext.
    #>
    [OutputType()]
    param (
        $Context
    )
    $php_dir = $Context.PhpDir
    $stability = if ($Context.Nightly) {
        'dev'
    } else {
        'stable'
    }
    $asset = Get-PhpReleaseAsset -Context $Context -Type debug -Stability $stability
    $url = "$($Context.Builder)/releases/download/php$($Context.Version)/$asset"
    Get-File -Url $url -FallbackUrl "$($Context.Config.phpWindows)/releases/archives/$asset" -OutFile "$php_dir\$asset"
    Expand-Archive -Path $php_dir\$asset -DestinationPath $php_dir -Force
    Get-ChildItem -Path $php_dir -Filter php_*.pdb | Move-Item -Destination $Context.ExtDir
}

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

function Install-PhpArchive
{
    <#
    .Synopsis
    Extracts and validates a PHP build before replacing files in the installation directory.

    .Parameter Context
    The Windows PHP setup context returned by New-PhpContext.

    .Parameter Archive
    The local PHP archive.

    .Parameter Release
    The exact PHP release expected in the archive.

    .Parameter Update
    Back up replaced files so a failed patch update can be rolled back.
    #>
    [OutputType()]
    param (
        $Context,
        [string]$Archive,
        [string]$Release,
        [switch]$Update
    )
    $php_dir = $Context.PhpDir
    $stage = Join-Path $php_dir ([IO.Path]::GetRandomFileName())
    try {
        [IO.Compression.ZipFile]::ExtractToDirectory($Archive, $stage)
        $actual = Get-PhpBuildInfo $stage
        if (-not $actual -or $actual.FullVersion -ne $Release -or $actual.Architecture -ne $Context.Architecture -or
            $actual.ThreadSafe -ne $Context.ThreadSafe) {
            throw "Could not run PHP $Release with the requested architecture and thread safety"
        }
        foreach ($directory in [IO.Directory]::EnumerateDirectories($stage, '*', 'AllDirectories')) {
            [void][IO.Directory]::CreateDirectory($php_dir + $directory.Substring($stage.Length))
        }
        if ($Update) {
            $Context.UpdateStarted = $true
            Merge-PhpUpdate $stage $php_dir
            return
        }
        foreach ($file in [IO.Directory]::EnumerateFiles($stage, '*', 'AllDirectories')) {
            [IO.File]::Move($file, $php_dir + $file.Substring($stage.Length), $true)
        }
    } finally {
        if ([IO.Directory]::Exists($stage)) {
            [IO.Directory]::Delete($stage, $true)
        }
    }
}

function Install-PhpBuild
{
    <#
    .Synopsis
    Installs the requested PHP build with PhpManager as a fallback.

    .Parameter Context
    The Windows PHP setup context returned by New-PhpContext.
    #>
    [OutputType()]
    param (
        $Context
    )
    if ([version]$Context.Version -lt [version]$Context.Config.minimumX64 -and -not (Get-Module -ListAvailable -Name VcRedist)) {
        $vc = $Context.Config.vcRedist
        Install-PSPackage VcRedist "VcRedist-$($vc.version)\VcRedist\VcRedist" "$($vc.repository)/archive/v$($vc.version).zip" Get-VcList
    }
    try {
        Install-PhpFromCache $Context
    } catch {
        Write-Verbose "Falling back to Install-Php: $_"
        Install-Php -Version $Context.Version -Architecture $Context.Architecture -ThreadSafe $Context.ThreadSafe -InstallVC -Path $Context.PhpDir -TimeZone UTC -InitialPhpIni production -Force
    }
}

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

function Install-PhpNightly
{
    <#
    .Synopsis
    Installs the requested nightly PHP build.

    .Parameter Context
    The Windows PHP setup context returned by New-PhpContext.

    .Outputs
    The commit identifier for the setup log, when available.
    #>
    [OutputType([string])]
    param (
        $Context
    )
    $php_dir = $Context.PhpDir
    $url = "$($Context.Builder)/releases/latest/download/Get-PhpNightly.ps1"
    Get-File -Url $url -FallbackUrl $Context.Config.nightlyFallback -OutFile "$php_dir\Get-PhpNightly.ps1" > $null 2>&1
    & "$php_dir\Get-PhpNightly.ps1" -Architecture $Context.Architecture -ThreadSafe $Context.ThreadSafe -Path $php_dir -Version $Context.Version > $null 2>&1
    if (Test-Path $php_dir\COMMIT) {
        return " ($( Get-Content $php_dir\COMMIT ))"
    }
}

function Merge-PhpUpdate
{
    <#
    .Synopsis
    Applies a staged PHP patch and restores replaced files if the update fails.

    .Parameter Stage
    The directory containing the validated build.

    .Parameter Destination
    The existing PHP installation on the same volume.
    #>
    [OutputType()]
    param (
        [string]$Stage,
        [string]$Destination
    )
    $backup = Join-Path $Destination ([IO.Path]::GetRandomFileName())
    [void][IO.Directory]::CreateDirectory($backup)
    $changes = @{}
    try {
        foreach ($file in [IO.Directory]::EnumerateFiles($Stage, '*', 'AllDirectories')) {
            $target = $Destination + $file.Substring($Stage.Length)
            $previous = $null
            if ([IO.File]::Exists($target)) {
                $previous = [IO.Path]::Combine($backup, [string]$changes.Count)
                [IO.File]::Replace($file, $target, $previous)
            } else {
                [IO.File]::Move($file, $target)
            }
            $changes[$target] = $previous
        }
    } catch {
        $failed = @()
        foreach ($target in $changes.Keys) {
            try {
                if ($changes[$target]) {
                    [IO.File]::Move($changes[$target], $target, $true)
                } else {
                    [IO.File]::Delete($target)
                }
            } catch {
                $failed += $target
            }
        }
        if ($failed) {
            throw "PHP update failed: $_. Could not restore $failed. Backups retained in $backup"
        }
        [IO.Directory]::Delete($backup, $true)
        throw
    }
    [IO.Directory]::Delete($backup, $true)
}

function Resolve-PhpInstallation
{
    <#
    .Synopsis
    Selects the setup operation for the requested PHP build.

    .Parameter Context
    The Windows PHP setup context returned by New-PhpContext.

    .Parameter Installed
    The detected installation, if any.

    .Outputs
    The operation to perform on the runner.
    #>
    [OutputType([string])]
    param (
        $Context,
        $Installed
    )
    if ($Context.Version -eq 'pre') {
        if (-not $Installed) {
            throw 'No pre-installed PHP version found'
        }
        $Context.Version = $Installed.MajorMinorVersion
        $Context.Architecture = $Installed.Architecture
        $Context.Nightly = [version]$Context.Version -ge $Context.NightlyVersion
    }
    if (-not $Installed -or $Installed.MajorMinorVersion -ne $Context.Version -or
        $Installed.ThreadSafe -ne $Context.ThreadSafe) {
        if ($Context.Nightly) {
            return 'Nightly'
        }
        return 'Install'
    }
    # The OS architecture is a default for a new installation only.
    if ($Context.Architecture -ne $Installed.Architecture) {
        $Context.Architecture = $Installed.Architecture
        # The prefetched archive belongs to the other architecture.
        if ($Context.Downloads) {
            $Context.Downloads.Releases = $null
        }
    }
    if ($Context.Update -or $Context.Debug -or $Context.ThreadSafe) {
        return 'Update'
    }
    return 'Reuse'
}

function Test-PhpInstallation
{
    <#
    .Synopsis
    Verifies the installed PHP series, architecture and thread safety.

    .Parameter Context
    The Windows PHP setup context returned by New-PhpContext.

    .Outputs
    The verified installation reported by PhpManager.
    #>
    [OutputType([psobject])]
    param (
        $Context
    )
    $php = Get-Php -Path $Context.PhpDir
    if (-not $php -or $php.MajorMinorVersion -ne $Context.Version -or
        $php.ThreadSafe -ne $Context.ThreadSafe -or $php.Architecture -ne $Context.Architecture) {
        throw "Could not setup PHP $($Context.Version) $($Context.Architecture) with the requested thread safety"
    }
    return $php
}

function Update-PhpBuild
{
    <#
    .Synopsis
    Updates an installed PHP build to the latest available patch.

    .Description
    Use the mirror only when it matches the official release index. Let PhpManager resolve other builds.

    .Parameter Context
    The Windows PHP setup context returned by New-PhpContext.

    .Parameter Installed
    The current PHP build information.

    .Outputs
    When PhpManager handles the update, it returns whether it installed a newer release.
    #>
    [OutputType([bool])]
    param (
        $Context,
        $Installed
    )
    $downloads = $Context.Downloads
    if ($downloads.Releases -and $Installed.FullVersion -match '^\d+\.\d+\.\d+$') {
        $Context.UpdateStarted = $false
        try {
            $releases = $downloads.Releases.GetAwaiter().GetResult() | ConvertFrom-Json -ErrorAction Stop
            $latest = $releases.($Context.Version).version
            if ($latest -notmatch '^\d+\.\d+\.\d+$' -or -not $latest.StartsWith("$($Context.Version).")) {
                throw 'Missing or invalid PHP release version'
            }
            if ([version]$Installed.FullVersion -ge [version]$latest) {
                return
            }
            if ($Context.Manifest.stable.version -ne $latest) {
                throw 'PHP mirror is out of date'
            }
            Install-PhpFromCache $Context -Update
            return
        } catch {
            # A version check cannot determine whether every file was replaced.
            if ($Context.UpdateStarted) {
                throw
            }
            Write-Verbose "Falling back to Update-Php: $_"
        }
    }
    Update-Php -Path $Context.PhpDir
}
