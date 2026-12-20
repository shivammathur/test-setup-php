BeforeAll {
  $src = Join-Path $PSScriptRoot '../src'
  . "$src/scripts/win32.generated.ps1"
  . "$src/scripts/extensions/add_extensions.ps1"

  # Stub PhpManager so the same tests run without a Windows PHP installation.
  function Get-Php($Path) { throw 'Unexpected PHP probe' }
  function Update-Php($Path) { throw 'Unexpected PHP update' }
  function Get-PhpExtension($Path) { throw 'Unexpected DLL probe' }
  function Install-PhpExtension($Extension, $Version, $Path, $AdditionalFilesPath, $MinimumStability, $MaximumStability, $NoDependencies) {
    throw 'Unexpected extension installation'
  }
  function Get-PhpIniKey($Key, $Path) { 'Off' }
}

Describe 'Windows installation' {
  BeforeEach {
    $context = New-PhpContext $src '8.4' production
    $context.PhpDir = $TestDrive
    $context.ExtDir = Join-Path $TestDrive 'ext'
    $context.Debug = $context.ThreadSafe = $context.Update = $false
    $php = @{ MajorMinorVersion = $context.Version; Architecture = $context.Architecture; ThreadSafe = $false }
  }

  It 'distinguishes reuse, update and a different build' {
    Resolve-PhpInstallation $context $php | Should -Be Reuse
    $context.Update = $true
    Resolve-PhpInstallation $context $php | Should -Be Update
    $context.ThreadSafe = $true
    Resolve-PhpInstallation $context $php | Should -Be Install
    $context.Nightly = $true
    Resolve-PhpInstallation $context $null | Should -Be Nightly
  }

  It 'keeps the installed architecture for pre-installed PHP' {
    $context.Version = 'pre'
    $php.Architecture = 'x86'
    Resolve-PhpInstallation $context $php | Should -Be Reuse
    $context.Architecture | Should -Be x86
    $context.Version | Should -Be $php.MajorMinorVersion
  }

  It 'restores php.ini even if the existing PHP cannot run' {
    Set-Content "$TestDrive/php.exe" ''
    Set-Content "$TestDrive/php.ini" 'previous'
    Mock Get-Php { throw 'broken executable' }
    Get-InstalledPhp $context | Should -BeNullOrEmpty
    Should -Invoke Get-Php -Exactly -Times 1
    Get-Content "$TestDrive/php.ini" | Should -Be previous
  }

  It 'uses the selected INI without changing the source templates' {
    $before = (Get-FileHash "$src/configs/ini/php.ini").Hash
    $context.Ini = 'none'
    Set-Content "$TestDrive/php.ini" 'old setting'
    Add-PhpConfig $context
    $settings = Get-Content "$TestDrive/php.ini"
    $settings | Should -Contain "extension_dir=$($context.ExtDir)"
    $settings | Should -Not -Contain 'old setting'
    (Get-FileHash "$src/configs/ini/php.ini").Hash | Should -Be $before
  }

  It 'rejects an archive for a different release before downloading it' {
    $context.Architecture = 'x64'
    $context.Manifest = @{stable = @{version = '8.4.1'; php = @{nts = @{x64 = 'php-8.4.2-nts-Win32-vs17-x64.zip'}}}}
    { Start-PhpArchive $context } | Should -Throw '*Unexpected Windows PHP release*'
  }

  It 'checks official patch availability before using the mirror for <scenario>' -ForEach @(
    @{ scenario = 'a current install'; current = '8.4.2'; latest = '8.4.2'; mirror = '8.4.2'; direct = 0; fallback = 0 }
    @{ scenario = 'a newer install'; current = '8.4.3'; latest = '8.4.2'; mirror = '8.4.2'; direct = 0; fallback = 0 }
    @{ scenario = 'a matching update'; current = '8.4.1'; latest = '8.4.2'; mirror = '8.4.2'; direct = 1; fallback = 0 }
    @{ scenario = 'a stale mirror'; current = '8.4.1'; latest = '8.4.2'; mirror = '8.4.1'; direct = 0; fallback = 1 }
    @{ scenario = 'invalid metadata'; current = '8.4.1'; latest = '8.5.1'; mirror = '8.5.1'; direct = 0; fallback = 1 }
  ) {
    $php.FullVersion = $current
    $context.Manifest = @{stable = @{version = $mirror}}
    $json = @{$context.Version = @{version = $latest}} | ConvertTo-Json
    $context.Downloads = @{Releases = [Threading.Tasks.Task]::FromResult($json)}
    Mock Install-PhpFromCache {}
    Mock Update-Php {}
    Update-PhpBuild $context $php
    Should -Invoke Install-PhpFromCache -Exactly -Times $direct -ParameterFilter { $Update }
    Should -Invoke Update-Php -Exactly -Times $fallback
  }

  It 'preserves php.ini on a direct patch update' {
    $context.Downloads = @{Archive = [Threading.Tasks.Task]::FromResult([byte[]](1,2,3))}
    $context.Manifest = @{stable = @{version = '8.4.2'}}
    Set-Content "$TestDrive/php.ini" 'custom'
    Set-Content "$TestDrive/php.ini-production" 'production'
    Mock Get-PhpReleaseAsset { 'release.zip' }
    Mock Install-PhpArchive {}
    Install-PhpFromCache $context -Update
    Get-Content "$TestDrive/php.ini" | Should -Be 'custom'
    Should -Invoke Install-PhpArchive -Times 1 -Exactly
  }

  It 'only uses a prefetched CA bundle when the checksum is valid (<valid>)' -ForEach @(
    @{ valid = $true }
    @{ valid = $false }
  ) {
    $context.Config.caFile = 'test-ca.pem'
    $caPath = Join-Path $TestDrive $context.Config.caFile
    [IO.File]::WriteAllText($caPath, 'previous')
    $bytes = [Text.Encoding]::ASCII.GetBytes('new')
    $digest = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes))
    if (!$valid) { $digest = 'wrong' }
    $context.Downloads = @{CA = @{
      Bundle = [Threading.Tasks.Task]::FromResult($bytes)
      Checksum = [Threading.Tasks.Task]::FromResult("$digest  test-ca.pem")
      Algorithm = 'SHA256'
    }}
    $context.Ini = 'none'
    $verified = Receive-PhpCAInfo $context
    Add-PhpConfig $context -CAPath $verified
    $ini = Get-Content "$TestDrive/php.ini"
    if ($valid) {
      [IO.File]::ReadAllText($caPath) | Should -Be 'new'
      $ini | Should -Contain "curl.cainfo=$caPath"
      $ini | Should -Contain "openssl.cafile=$caPath"
    } else {
      [IO.File]::ReadAllText($caPath) | Should -Be 'previous'
      $verified | Should -BeNullOrEmpty
      $ini | Should -Not -Contain "curl.cainfo=$caPath"
    }
  }
}

Describe 'Targeted Windows extension activation' {
  BeforeEach {
    $php_dir = $TestDrive
    $ext_dir = (New-Item (Join-Path $TestDrive ([IO.Path]::GetRandomFileName())) -ItemType Directory -ErrorAction Stop).FullName
    $ini = Join-Path $php_dir 'php.ini'
    [IO.File]::WriteAllText($ini, "; settings`r`n")
    $version = '8.4'
    $arch = 'x64'
    $context = New-PhpContext $src $version production
    $installed = @{ Architecture = $arch; ApiVersion = 42; ThreadSafe = $false; FullVersion = '8.4.1'; VCVersion = 17 }
    $tick, $cross = 'ok', 'failed'
    Mock Add-Log { if ($mark -eq 'failed') { throw $message } }
    Mock Enable-ExtensionDependencies {}
    Mock Install-PhpExtension {}
    Mock Get-PhpExtension {
      $name = [IO.Path]::GetFileNameWithoutExtension($Path) -replace '^php_|\d+$', ''
      $type = if ($name -eq 'engine') { 'Zend' } else { 'Php' }
      $api = if ((Get-Content -LiteralPath $Path) -eq 'stale') { 41 } else { 42 }
      [pscustomobject]@{Name = $name; Handle = $name; Filename = $Path; Architecture = $arch; ApiVersion = $api
        Type = $type; ThreadSafe = $false; Version = '1.2.3'}
    }
    Mock Get-LoadedExtension {
      foreach ($item in $Name) {
        if ($item -eq 'builtin' -or (Select-String -Path $ini -Pattern "php_${item}\d*\.dll" -Quiet)) { $item }
      }
    }
  }

  It 'only inspects the requested DLL and writes the <directive> directive once' -ForEach @(
    @{ moduleName = 'sample'; directive = 'extension' }
    @{ moduleName = 'engine'; directive = 'zend_extension' }
  ) {
    $dll = Join-Path $ext_dir "php_$moduleName.dll"
    Set-Content $dll 'current'
    Set-Content "$ext_dir/php_unrelated.dll" 'unrelated'
    Add-Extension $moduleName
    Add-Extension $moduleName
    @(Get-Content $ini | Where-Object { $_ -match 'extension=' }) | Should -Be @("$directive=$dll")
    Should -Invoke Get-PhpExtension -Times 0 -ParameterFilter { $Path -ne $dll }
    Should -Invoke Install-PhpExtension -Times 0
  }

  It 'finds a versioned DLL when the exact filename targets another PHP API' {
    Set-Content "$ext_dir/php_sample.dll" 'stale'
    Set-Content "$ext_dir/php_sample2.dll" 'current'
    Set-Content "$ext_dir/php_sample_extra.dll" 'unrelated'
    Add-Extension sample
    Get-Content $ini | Should -Contain "extension=$(Join-Path $ext_dir 'php_sample2.dll')"
    Should -Invoke Get-PhpExtension -Times 2 -Exactly
    Should -Invoke Install-PhpExtension -Times 0
  }

  It 'leaves builtins alone and delegates missing extensions to PhpManager' {
    Add-Extension builtin
    Add-Extension absent
    Should -Invoke Get-PhpExtension -Times 0
    Should -Invoke Install-PhpExtension -Times 1 -Exactly -ParameterFilter { $Extension -eq 'absent' }
  }

  It 'probes a batch together and activates duplicate requests once' {
    Set-Content "$ext_dir/php_sample.dll" 'current'
    Set-Content "$ext_dir/php_engine.dll" 'current'
    Add-ExtensionBatch builtin,sample,engine,sample
    Should -Invoke Get-LoadedExtension -Times 2 -Exactly
    Should -Invoke Get-PhpExtension -Times 2 -Exactly
    Should -Invoke Install-PhpExtension -Times 0
    @(Select-String -Path $ini -Pattern 'extension=').Count | Should -Be 2
  }

  It 'checks builtins without enumerating DLLs or changing the INI' {
    $before = (Get-FileHash $ini).Hash
    Add-ExtensionBatch builtin,builtin
    Should -Invoke Get-LoadedExtension -Times 1 -Exactly -ParameterFilter { $Name.Count -eq 1 }
    Should -Invoke Get-PhpExtension -Times 0
    Should -Invoke Install-PhpExtension -Times 0
    (Get-FileHash $ini).Hash | Should -Be $before
  }

  It 'installs missing DLLs and still enables local modules in a mixed batch' {
    Set-Content "$ext_dir/php_sample.dll" 'current'
    Add-ExtensionBatch sample,absent,builtin
    Should -Invoke Install-PhpExtension -Times 1 -Exactly -ParameterFilter { $Extension -eq 'absent' }
    Get-Content $ini | Should -Contain "extension=$(Join-Path $ext_dir 'php_sample.dll')"
  }

  It 'restores the original INI byte for byte when a DLL fails to load' {
    Set-Content "$ext_dir/php_sample.dll" 'current'
    $before = (Get-FileHash $ini).Hash
    Mock Get-LoadedExtension {}
    { Enable-LocalExtension sample } | Should -Throw '*failed to load*'
    (Get-FileHash $ini).Hash | Should -Be $before
  }

  It 'uses a compatible cached version and preserves the installed DLL on a failed replacement' {
    Set-Content "$ext_dir/sample-1.2.3" 'current'
    Add-Extension sample stable '1.2.3'
    Should -Invoke Install-PhpExtension -Times 0
    Set-Content "$ext_dir/sample-2.0.0" 'stale'
    Mock Install-PhpExtension { throw 'unavailable' }
    { Add-Extension sample stable '2.0.0' } | Should -Throw '*Could not install*'
    Get-Content "$ext_dir/php_sample.dll" | Should -Be current
  }
}
