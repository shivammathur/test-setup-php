# Generated from src/scripts/win32 by npm run bundle:win32. Edit the source functions.

# Keep logs on the success stream so callers can redirect them.
Function Add-Log($mark, $subject, $message) {
  $color = if ($mark -eq $tick) { 32 } else { 31 }
  "`e[${color};1m$mark `e[0m`e[34;1m$subject `e[0m`e[90;1m$message `e[0m"
  if ($mark -ne $tick -and $env:fail_fast -eq 'true') {
    Write-Error $message -ErrorAction Stop
  }
}

# Function to run sensitive code without tracing. Expand tokens inside the script block.
Function Invoke-WithoutTrace([scriptblock]$Script) {
  Set-PSDebug -Off
  $previous_trace = $setup_php_trace
  $setup_php_trace = 0
  try {
    & $Script
  } finally {
    Set-PSDebug -Trace $previous_trace
  }
}

# Function to set output on GitHub Actions.
Function Set-Output() {
  param(
    [Parameter(Position = 0, Mandatory = $true)]
    [ValidateNotNull()]
    [ValidateLength(1, [int]::MaxValue)]
    [string]
    $output,
    [Parameter(Position = 1, Mandatory = $true)]
    [ValidateNotNull()]
    [ValidateLength(1, [int]::MaxValue)]
    [string]
    $value
  )
  if ($env:GITHUB_ACTIONS -eq 'true') {
    Add-Content "$output=$value" -Path $env:GITHUB_OUTPUT -Encoding utf8
  }
}

Function Step-Log($message) {
  "`n`e[90;1m==> `e[0m`e[37;1m$message `e[0m"
}

# Function to set OpenSSL config.
Function Add-OpenSSLConf {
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

# Function to add CA certificates to PHP.
Function Add-PhpCAInfo {
  try {
    Update-PhpCAInfo -Path $php_dir -Source Curl
  } catch {
    Add-Log $cross PHP "Could not fetch CA certificate bundle from Curl"
    Update-PhpCAInfo -Path $php_dir -Source CurrentUser
  }
}

# Function to set PHP config.
Function Add-PhpConfig($Context, [string] $CAPath) {
  $ini = $Context.Ini
  $php_dir = $Context.PhpDir
  $ext_dir = $Context.ExtDir
  $current = Get-Content -Path $php_dir\php.ini-current -ErrorAction SilentlyContinue
  if($ini -eq 'development' -or ($ini -eq 'production' -and $current -and $current -ne 'production')) {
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

Function Initialize-PhpExtensions($Context) {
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
    if (![IO.File]::Exists($path)) { continue }
    # After a PHP upgrade a builtin module may still have a stale DLL on disk.
    if (Get-LoadedExtension $name -NoIni) {
      Remove-Item -LiteralPath $path -Force
    } else {
      $shared += $name
    }
  }
  if ($shared.Count) { Enable-LocalExtension -Extension $shared -IfAvailable }
}

# Function to fetch a file from a URL.
Function Get-File {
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
      if($OutFile -ne '') {
        Invoke-WebRequest -Uri $Url -OutFile $OutFile -TimeoutSec $TimeoutSec
      } else {
        Invoke-WebRequest -Uri $Url -TimeoutSec $TimeoutSec
      }
      break;
    } catch {
      if ($i -eq ($Retries - 1)) {
        if($FallbackUrl) {
          try {
            if($OutFile -ne '') {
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

# Function to get an asset name from the PHP builder release manifest.
Function Get-PhpReleaseAsset {
  param (
    $Context,
    [ValidateSet('php', 'debug')]
    [string]$Type,
    [ValidateSet('stable', 'dev')]
    [string]$Stability = 'stable'
  )

  if($null -eq $Context.Manifest) {
    $Context.Manifest = Invoke-RestMethod "$($Context.Builder)/releases/download/php$($Context.Version)/manifest.json"
  }
  $thread_safety = if($Context.ThreadSafe) { 'ts' } else { 'nts' }
  $asset = $Context.Manifest.$Stability.$Type.$thread_safety.($Context.Architecture)
  if($null -eq $asset) {
    throw "Asset not found in the php$($Context.Version) release manifest"
  }
  return $asset
}

# Return the INI path only after checking the downloaded bundle against its digest.
Function Receive-PhpCAInfo($Context) {
  $ca = $Context.Downloads.CA
  if (!$ca) { return }
  try {
    $bytes = $ca.Bundle.GetAwaiter().GetResult()
    $checksum = $ca.Checksum.GetAwaiter().GetResult()
    $stream = [IO.MemoryStream]::new($bytes, $false)
    try {
      $hash = Get-FileHash -InputStream $stream -Algorithm $ca.Algorithm -ErrorAction Stop
    } finally {
      $stream.Dispose()
    }
    if (!$bytes.Length -or ($checksum -split '\s+')[0] -ne $hash.Hash) {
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

# Start the entire download without waiting for response headers on the setup thread.
Function Start-PhpArchive($Context) {
  $asset = Get-PhpReleaseAsset -Context $Context -Type php
  $release = $Context.Manifest.stable.version
  if ($asset -notmatch '^php-(?<release>\d+\.\d+\.\d+)(?<nts>-nts)?-Win32-v[sc]\d+-(?<arch>x\d+)\.zip$' -or
      $Matches.release -ne $release -or !$release.StartsWith("$($Context.Version).") -or
      $Matches.arch -ne $Context.Architecture -or [bool]$Matches.nts -eq $Context.ThreadSafe) {
    throw 'Unexpected Windows PHP release'
  }
  $url = "$($Context.Builder)/releases/download/php$($Context.Version)/$asset"
  $Context.Downloads.Archive = $Context.Downloads.Client.GetByteArrayAsync($url)
}

# Use the same certificate source and checksum policy as the installed PhpManager.
Function Start-PhpCAInfo($Context) {
  $downloads = $Context.Downloads
  if (!$downloads) { return }
  try {
    $source = & (Get-Module PhpManager) {
      @{
        Url = $script:CACERT_PEM_URL
        Checksum = $script:CACERT_CHECKSUM_URL
        Algorithm = $script:CACERT_CHECKSUM_ALGORITHM
      }
    }
    if (!$source.Url -or !$source.Checksum -or !$source.Algorithm) { return }
    $downloads.CA = @{
      Bundle = $downloads.Client.GetByteArrayAsync($source.Url)
      Checksum = $downloads.Client.GetStringAsync($source.Checksum)
      Algorithm = $source.Algorithm
    }
  } catch {
    Write-Verbose "Could not prefetch CA certificates: $_"
  }
}

Function Start-PhpDownloads($Context, [string[]] $ToolUrls) {
  if ($Context.Architecture -ne 'x64' -or $Context.ThreadSafe -or $Context.Debug -or
      $Context.Version -eq 'pre' -or $Context.Nightly -or
      [version]$Context.Version -lt [version]$Context.Config.minimumDirectInstall) { return }

  $client = [Net.Http.HttpClient]::new()
  $Context.Downloads = @{
    Client = $client
    Tools = [hashtable]::new([StringComparer]::Ordinal)
  }
  $requests = $Context.Downloads
  $client.DefaultRequestHeaders.UserAgent.ParseAdd($tool_user_agent)
  $client.Timeout = [TimeSpan]::FromSeconds($Context.Config.prefetchTimeoutSeconds)
  if (!(Test-Path -LiteralPath "$($Context.BinDir)\PhpManager\PhpManager.psm1" -PathType Leaf)) {
    $requests.PhpManager = $client.GetByteArrayAsync($Context.Config.phpManager)
  }
  foreach ($url in $ToolUrls) {
    if (!$requests.Tools.ContainsKey($url)) { $requests.Tools[$url] = $client.GetByteArrayAsync($url) }
  }

  # File metadata is only a prefetch hint. Probe the executable before choosing a build.
  $current = (Get-Item "$($Context.PhpDir)\php.exe" -ErrorAction SilentlyContinue).VersionInfo
  if ("$($current.FileMajorPart).$($current.FileMinorPart)" -eq $Context.Version) {
    if (!$Context.Update) { return }
    $requests.CurrentVersion = "$($Context.Version).$($current.FileBuildPart)"
    $requests.Releases = $client.GetStringAsync("$($Context.Config.phpWindows)/releases/releases.json")
  }
  $requests.Manifest = $client.GetStringAsync("$($Context.Builder)/releases/download/php$($Context.Version)/manifest.json")
}

Function Stop-PhpDownloads($Context) {
  if ($Context.Downloads) {
    $Context.Downloads.Client.Dispose()
    $Context.Downloads = $null
  }
}

# Function to add an environment variable.
Function Add-Env {
  param(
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

# Function to add environment variables using a PATH.
Function Add-EnvPATH {
  param(
    [string]$EnvPATH
  )
  if(-not(Test-Path $EnvPATH)) {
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

# Function to add a location to PATH.
Function Add-Path {
  param(
    [string]$PathItem,
    [switch]$Force
  )
  if(-not($Force) -and "$env:PATH;".contains("$PathItem;")) {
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

# Function to add a line to a powershell profile safely.
Function Add-ToProfile {
  param(
    [Parameter(Position = 0, Mandatory = $true)]
    [ValidateNotNull()]
    [ValidateLength(1, [int]::MaxValue)]
    [string]
    $input_profile,
    [Parameter(Position = 1, Mandatory = $true)]
    [ValidateNotNull()]
    [ValidateLength(1, [int]::MaxValue)]
    [string]
    $search,
    [Parameter(Position = 2, Mandatory = $true)]
    [ValidateNotNull()]
    [ValidateLength(1, [int]::MaxValue)]
    [string]
    $value
  )
  if($null -eq (Get-Content $input_profile | findstr $search)) {
    Add-Content -Path $input_profile -Value $value
  }
}

# Function to get a clean Powershell profile.
Function Get-CleanPSProfile {
  if(-not(Test-Path -LiteralPath $profile)) {
    New-Item -Path $profile -ItemType "file" -Force > $null 2>&1
  }
  Set-Content $current_profile -Value ''
  Add-ToProfile $profile $current_profile.replace('\', '\\') ". $current_profile"
}

# Function to fetch PATH from the registry.
Function Get-PathFromRegistry {
  $env:Path = [System.Environment]::GetEnvironmentVariable("Path","User") + ";" +
          [System.Environment]::GetEnvironmentVariable("Path","Machine")
  Add-ToProfile $current_profile 'Get-PathFromRegistry' 'Function Get-PathFromRegistry { $env:Path = [System.Environment]::GetEnvironmentVariable("Path", "User") + ";" + [System.Environment]::GetEnvironmentVariable("Path", "Machine") }; Get-PathFromRegistry'
}

Function Initialize-Runner($Context) {
  $env:PHPTS = if ($Context.ThreadSafe) { '' } else { '-nts' }
  $env:GROUP = if ($env:GITHUB_ACTIONS -eq 'true') { '::group::' } else { '' }
  $env:END_GROUP = if ($env:GITHUB_ACTIONS -eq 'true') { '::endgroup::' } else { '' }

  if (!$Context.SelfHosted) {
    if (!(Test-Path -LiteralPath $Context.Profile)) {
      New-Item $Context.Profile -ItemType File -Force >$null
    }
    Add-Path -PathItem $Context.BinDir -Force
    return
  }

  if ($env:RUNNER -eq 'github') { throw 'Runner set as github in self-hosted environment' }
  if ($Context.Version -ne 'pre' -and [version]$Context.Version -lt [version]$Context.Config.minimumSelfHosted) {
    throw "PHP $($Context.Version) is not supported on self-hosted runner"
  }
  Get-CleanPSProfile >$null 2>&1
  foreach ($dir in $Context.BinDir, $Context.PhpDir) {
    New-Item $dir -ItemType Directory -Force >$null
    Add-Path -PathItem $dir
  }
  if (!(Get-Module -ListAvailable -Name VcRedist)) {
    Install-Module -Name VcRedist -Force
  }
  setx PHPROOT $Context.PhpDir >$null
  Add-Env -EnvName RUNNER_TOOL_CACHE -EnvValue $env:TEMP
}

Function New-PhpContext {
  param([string] $Source, [string] $Version, [string] $Ini)

  $config = Get-Content "$Source/configs/windows.json" -Raw | ConvertFrom-Json
  $versions = Get-Content "$Source/configs/php-versions.json" -Raw | ConvertFrom-Json
  $selfHosted = !$env:ImageOS -and !$env:ImageVersion
  $phpDir = $config.phpRoot
  $binDir = $phpDir
  $profilePath = "$PSHOME\Profile.ps1"
  if ($selfHosted) {
    $phpDir += $Version
    $binDir = $config.binDir
    $profilePath = "$env:TEMP\setup-php.ps1"
  }
  $arch = if ([Environment]::Is64BitOperatingSystem -and
      ($Version -eq 'pre' -or [version]$Version -ge [version]$config.minimumX64)) { 'x64' } else { 'x86' }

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

# Activate independent local extensions in one INI update. A missing module,
# a dependency or a failed load needs the usual ordered per-extension handling.
Function Add-ExtensionBatch([string[]] $Extension) {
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
    foreach ($name in $Extension) { Add-Extension $name }
    return
  }
  foreach ($name in $Extension) { Add-Log $tick $name 'Enabled' }
}

# Use PHP's own module name and the DLL's type. No extension inventory is needed.
Function Enable-LocalExtension {
  param([Parameter(Mandatory)][string[]] $Extension, $Info, [switch] $IfAvailable)

  $missing = @()
  $modules = @(foreach ($name in $Extension) {
    $module = if ($Info) { $Info } else { Get-LocalExtension $name }
    if ($module) {
      $module
    } elseif (!$IfAvailable) {
      $missing += $name
    }
  })
  if (!$modules -and !$missing) { return }

  # Modules without a DLL may already be compiled into the selected PHP.
  $names = $missing
  if ($modules) { $names += $modules.Name }
  $loaded = @(Get-LoadedExtension $names)
  foreach ($name in $missing) {
    if ($name -notin $loaded) { throw "No compatible DLL for $name" }
  }
  $pending = @($modules | Where-Object { $_.Name -notin $loaded })
  if (!$pending) { return }

  $path = Join-Path $php_dir 'php.ini'
  $original = [IO.File]::ReadAllBytes($path)
  $directives = foreach ($module in $pending) {
    $key = if ($module.Type -eq 'Zend') { 'zend_extension' } else { 'extension' }
    "$key=$($module.Filename)"
  }
  try {
    Add-Content -LiteralPath $path -Value (@('') + $directives) -ErrorAction Stop
    $active = @(Get-LoadedExtension $pending.Name)
    foreach ($module in $pending) {
      if ($module.Name -notin $active) { throw "PHP failed to load $($module.Filename)" }
    }
  } catch {
    [IO.File]::WriteAllBytes($path, $original)
    throw
  }
}

# Passing a file to PhpManager inspects one DLL without discovering other modules.
Function Get-ExtensionInfo([string] $Path, [string] $Extension) {
  try {
    $info = Get-PhpExtension -Path $Path -ErrorAction Stop
  } catch {
    Write-Verbose "Cannot inspect ${Path}: $_"
    return
  }
  if ($info.Handle -ne $Extension -and $info.Name -ne $Extension) { return }
  if ($info.Architecture -ne $installed.Architecture) { return }
  if ($info.ApiVersion -and $info.ApiVersion -ne $installed.ApiVersion) { return }
  if ($null -ne $info.ThreadSafe -and $info.ThreadSafe -ne $installed.ThreadSafe) { return }
  return $info
}

# Ask this PHP process only about the supplied names, including built-in Zend modules.
Function Get-LoadedExtension {
  param([Parameter(Mandatory)][string[]] $Name, [switch] $NoIni)

  $check = 'foreach (array_slice($argv, 2) as $name) {
    if (extension_loaded($name) || extension_loaded($argv[1] . $name)) echo $name, PHP_EOL;
  }'
  $options = @()
  if ($NoIni) { $options += '-n' }
  $loaded = & "$php_dir\php.exe" @options -r $check -- 'Zend ' @Name 2>$null
  if ($LASTEXITCODE -ne 0) { throw 'Could not query loaded PHP extensions' }
  $loaded | Where-Object { $_ -in $Name }
}

# An upgrade may leave a stale DLL alongside the current build's versioned DLL.
Function Get-LocalExtension {
  param([Parameter(Mandatory)][ValidatePattern('^[a-z0-9_][a-z0-9_-]*$')][string] $Extension)

  $file = Join-Path $ext_dir "php_$Extension.dll"
  if ([IO.File]::Exists($file)) {
    $info = Get-ExtensionInfo $file $Extension
    if ($info) { return $info }
  }
  foreach ($path in [IO.Directory]::EnumerateFiles($ext_dir, "php_$Extension*.dll")) {
    if ([IO.Path]::GetFileNameWithoutExtension($path) -notmatch "^php_${Extension}[-_]?\d") { continue }
    $info = Get-ExtensionInfo $path $Extension
    if ($info) { return $info }
  }
}

Function Add-Printf($Context) {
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

# Function to install a powershell package from GitHub.
Function Install-PSPackage() {
  param(
    [Parameter(Position = 0, Mandatory = $true)]
    $package,
    [Parameter(Position = 1, Mandatory = $true)]
    $psm1_path,
    [Parameter(Position = 2, Mandatory = $true)]
    $url,
    [Parameter(Position = 3, Mandatory = $true)]
    $cmdlet,
    $Download
  )
  $module_path = "$bin_dir\$psm1_path.psm1"
  $imported = $false
  try {
    if(-not (Test-Path $module_path -PathType Leaf)) {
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
  } catch { }
  if($imported) {
    Add-ToProfile $current_profile "$package-search" "Import-Module $module_path"
  } else {
    Install-Module -Name $package -Force
  }
}

Function Install-PhpManager($Context) {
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

# Function to add debug symbols to PHP.
Function Add-DebugSymbols($Context) {
  $php_dir = $Context.PhpDir
  $stability = if ($Context.Nightly) { 'dev' } else { 'stable' }
  $asset = Get-PhpReleaseAsset -Context $Context -Type debug -Stability $stability
  $url = "$($Context.Builder)/releases/download/php$($Context.Version)/$asset"
  Get-File -Url $url -FallbackUrl "$($Context.Config.phpWindows)/releases/archives/$asset" -OutFile "$php_dir\$asset"
  Expand-Archive -Path $php_dir\$asset -DestinationPath $php_dir -Force
  Get-ChildItem -Path $php_dir -Filter php_*.pdb | Move-Item -Destination $Context.ExtDir
}

# A previous build's php.ini can load DLLs for a different PHP version.
Function Get-InstalledPhp($Context) {
  if (!(Test-Path -LiteralPath "$($Context.PhpDir)\php.exe" -PathType Leaf)) { return }
  if ($Context.Downloads) {
    try {
      $build = Get-PhpBuildInfo $Context.PhpDir
      if ($build) { return $build }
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
    if ($backup) { [IO.File]::Move($backup, $path) }
  }
}

# Inspect only the properties needed to select or validate a build. Never load
# another build's php.ini or extensions during this probe.
Function Get-PhpBuildInfo([string] $Path) {
  $probe = 'echo PHP_VERSION, " x", PHP_INT_SIZE * 8, " ", (int) PHP_ZTS;'
  $result = & "$Path\php.exe" -n -r $probe 2>$null
  if ($LASTEXITCODE -ne 0 -or $result -isnot [string] -or
      $result -notmatch '^(?<full>(?<series>\d+\.\d+)\.\d+) (?<arch>x\d+) (?<zts>[01])$') { return }

  return @{
    FullVersion = $Matches.full
    MajorMinorVersion = $Matches.series
    Architecture = $Matches.arch
    ThreadSafe = [bool][int]$Matches.zts
  }
}

# Extract once on the destination volume. Probe php.exe before replacing
# files, and merge the tree to preserve cached extensions and PhpManager.
Function Install-PhpArchive($Context, [string] $Archive, [string] $Release) {
  $php_dir = $Context.PhpDir
  $stage = Join-Path $php_dir ([IO.Path]::GetRandomFileName())
  try {
    [IO.Compression.ZipFile]::ExtractToDirectory($Archive, $stage)
    $actual = Get-PhpBuildInfo $stage
    if (!$actual -or $actual.FullVersion -ne $Release -or $actual.Architecture -ne $Context.Architecture -or
        $actual.ThreadSafe -ne $Context.ThreadSafe) {
      throw "Could not run PHP $Release with the requested architecture and thread safety"
    }
    foreach ($directory in [IO.Directory]::EnumerateDirectories($stage, '*', 'AllDirectories')) {
      [void][IO.Directory]::CreateDirectory($php_dir + $directory.Substring($stage.Length))
    }
    foreach ($file in [IO.Directory]::EnumerateFiles($stage, '*', 'AllDirectories')) {
      [IO.File]::Move($file, $php_dir + $file.Substring($stage.Length), $true)
    }
  } finally {
    if ([IO.Directory]::Exists($stage)) { [IO.Directory]::Delete($stage, $true) }
  }
}

Function Install-PhpBuild($Context) {
  if ([version]$Context.Version -lt [version]$Context.Config.minimumX64 -and !(Get-Module -ListAvailable -Name VcRedist)) {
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

# Function to install PHP directly from the GitHub releases cache.
Function Install-PhpFromCache($Context, [switch] $Update) {
  $php_dir = $Context.PhpDir
  $downloads = $Context.Downloads
  $asset = Get-PhpReleaseAsset -Context $Context -Type php
  $url = "$($Context.Builder)/releases/download/php$($Context.Version)/$asset"
  $archive = "$php_dir\$asset"
  if ($downloads -and !$downloads.Archive) { Start-PhpArchive $Context }
  Get-File -Url $url -FallbackUrl "$($Context.Config.phpWindows)/releases/archives/$asset" -OutFile $archive -Download $downloads.Archive
  if (!$Update) { Set-PhpDownloadCache -Path $php_dir CurrentUser }
  if ($downloads) {
    try {
      Install-PhpArchive $Context $archive $Context.Manifest.stable.version
      if (!$Update) {
        Copy-Item -Path $php_dir\php.ini-production -Destination $php_dir\php.ini -Force -ErrorAction Stop
      }
      return
    } catch {
      if ($Update) { throw }
      # PhpManager can install a missing VC runtime using the same cached archive.
      Write-Verbose "Falling back to PhpManager: $_"
    }
  }
  $php_manager = Get-Module PhpManager
  & $php_manager {
    param($url, $path)
    $php_version = Get-PhpVersionFromUrl -Url $url -ReleaseState Release
    Install-PhpFromUrl -Url $url -Path $path -PhpVersion $php_version -InstallVCRedist $true
  } $url $php_dir
  $ini_path = "$php_dir\php.ini"
  Copy-Item -Path $php_dir\php.ini-production -Destination $ini_path -Force
  Set-PhpIniKey -Key date.timezone -Value UTC -Path $ini_path
  Set-PhpIniKey -Key default_charset -Value UTF-8 -Path $ini_path
  Set-PhpIniKey -Key extension_dir -Value $Context.ExtDir -Path $ini_path
}

# Function to install nightly version of PHP
Function Install-PhpNightly($Context) {
  $php_dir = $Context.PhpDir
  $url = "$($Context.Builder)/releases/latest/download/Get-PhpNightly.ps1"
  Get-File -Url $url -FallbackUrl $Context.Config.nightlyFallback -OutFile "$php_dir\Get-PhpNightly.ps1" > $null 2>&1
  & "$php_dir\Get-PhpNightly.ps1" -Architecture $Context.Architecture -ThreadSafe $Context.ThreadSafe -Path $php_dir -Version $Context.Version > $null 2>&1
  if(Test-Path $php_dir\COMMIT) {
    return " ($( Get-Content $php_dir\COMMIT ))"
  }
}

Function Resolve-PhpInstallation($Context, $Installed) {
  if ($Context.Version -eq 'pre') {
    if (!$Installed) { throw 'No pre-installed PHP version found' }
    $Context.Version = $Installed.MajorMinorVersion
    $Context.Architecture = $Installed.Architecture
    $Context.Nightly = [version]$Context.Version -ge $Context.NightlyVersion
  }
  if (!$Installed -or $Installed.MajorMinorVersion -ne $Context.Version -or
      $Installed.ThreadSafe -ne $Context.ThreadSafe -or $Installed.Architecture -ne $Context.Architecture) {
    if ($Context.Nightly) { return 'Nightly' }
    return 'Install'
  }
  if ($Context.Update -or $Context.Debug -or $Context.ThreadSafe) { return 'Update' }
  return 'Reuse'
}

Function Test-PhpInstallation($Context) {
  $php = Get-Php -Path $Context.PhpDir
  if (!$php -or $php.MajorMinorVersion -ne $Context.Version -or
      $php.ThreadSafe -ne $Context.ThreadSafe -or $php.Architecture -ne $Context.Architecture) {
    throw "Could not setup PHP $($Context.Version) $($Context.Architecture) with the requested thread safety"
  }
  return $php
}

# The official index decides whether an update is due. Only use the mirror
# when it offers that exact patch, otherwise let PhpManager resolve the build.
Function Update-PhpBuild($Context, $Installed) {
  $downloads = $Context.Downloads
  if ($downloads.Releases -and $Installed.FullVersion -match '^\d+\.\d+\.\d+$') {
    try {
      $releases = $downloads.Releases.GetAwaiter().GetResult() | ConvertFrom-Json -ErrorAction Stop
      $latest = $releases.($Context.Version).version
      if ($latest -notmatch '^\d+\.\d+\.\d+$' -or !$latest.StartsWith("$($Context.Version).")) {
        throw 'Missing or invalid PHP release version'
      }
      if ([version]$Installed.FullVersion -ge [version]$latest) { return }
      if ($Context.Manifest.stable.version -ne $latest) { throw 'PHP mirror is out of date' }
      Install-PhpFromCache $Context -Update
      return
    } catch {
      Write-Verbose "Falling back to Update-Php: $_"
    }
  }
  Update-Php -Path $Context.PhpDir
}
