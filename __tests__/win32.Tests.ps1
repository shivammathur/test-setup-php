BeforeAll {
  $src = Join-Path $PSScriptRoot '../src'
  . "$src/scripts/win32.generated.ps1"
  . "$src/scripts/extensions/add_extensions.ps1"

  # Stub PhpManager so the same tests run without a Windows PHP installation.
  function Get-Php($Path) { throw 'Unexpected PHP probe' }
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
