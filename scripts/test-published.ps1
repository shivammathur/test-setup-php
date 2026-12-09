param(
    [Parameter(Mandatory)][string] $PhpVersion,
    [Parameter(Mandatory)][ValidateSet('nts', 'ts')][string] $ThreadSafety,
    [Parameter(Mandatory)][string] $ExtensionVersion
)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
$ProgressPreference = 'SilentlyContinue'
$evidence = New-Item -ItemType Directory -Path (Join-Path $PWD 'evidence') -Force
$phpExe = (Get-Command php.exe).Source
$phpDir = Split-Path $phpExe
$probeScript = Join-Path $PSScriptRoot 'probe.php'
$originalPath = $env:PATH
$cleanPath = "$phpDir;$env:SystemRoot\System32;$env:SystemRoot"
$env:EXPECTED_RDKAFKA = $ExtensionVersion

function Get-DllInventory {
    param([string] $Directory)
    @(Get-ChildItem $Directory -Filter '*.dll' -File -Recurse | ForEach-Object {
        [ordered]@{ name = $_.Name; path = $_.FullName; sha256 = (Get-FileHash $_.FullName -Algorithm SHA256).Hash }
    })
}

function Invoke-Probe {
    param([string] $Name, [string] $SearchPath)
    $env:PATH = $SearchPath
    try {
        $output = & $phpExe -d display_startup_errors=1 -d display_errors=1 -d extension=rdkafka $probeScript 2>&1 | Out-String
        $code = $LASTEXITCODE
        $output | Set-Content (Join-Path $evidence "$Name.txt")
        Write-Host "${Name}: exit $code"
        Write-Host $output
        [ordered]@{ name = $Name; exit_code = $code; output = $output }
    } finally {
        $env:PATH = $originalPath
    }
}

$identity = & $phpExe -r 'echo json_encode(["php"=>PHP_VERSION,"bits"=>PHP_INT_SIZE*8,"ts"=>PHP_ZTS,"ini"=>php_ini_loaded_file(),"openssl"=>OPENSSL_VERSION_TEXT,"rdkafka_loaded"=>extension_loaded("rdkafka")]);' | ConvertFrom-Json
if ($LASTEXITCODE -ne 0 -or !$identity.php.StartsWith("$PhpVersion.") -or $identity.bits -ne 64 -or [bool]$identity.ts -ne ($ThreadSafety -eq 'ts') -or $identity.rdkafka_loaded) {
    throw "Unexpected setup-php runtime: $($identity | ConvertTo-Json -Compress)"
}
$report = [ordered]@{
    php_requested = $PhpVersion
    thread_safety = $ThreadSafety
    extension_version = $ExtensionVersion
    runtime = $identity
    runtime_dlls_before = Get-DllInventory $phpDir
    probes = @()
}
$report | ConvertTo-Json -Depth 10 | Set-Content (Join-Path $evidence 'report.json')

$vs = if ($PhpVersion -eq '8.4') { 'vs17' } else { 'vs16' }
$archiveName = "php_rdkafka-$ExtensionVersion-$PhpVersion-$ThreadSafety-$vs-x64.zip"
$url = "https://downloads.php.net/~windows/pecl/releases/rdkafka/$ExtensionVersion/$archiveName"
$zip = Join-Path $env:RUNNER_TEMP $archiveName
$extract = Join-Path $env:RUNNER_TEMP 'published-rdkafka'
Invoke-WebRequest -Uri $url -OutFile $zip
Expand-Archive -LiteralPath $zip -DestinationPath $extract
$report.package_url = $url
$report.package_sha256 = (Get-FileHash $zip -Algorithm SHA256).Hash
$report.package_dlls = Get-DllInventory $extract
Get-ChildItem $extract -File -Recurse -Filter '*.dll' | ForEach-Object {
    $destination = if ($_.Name -eq 'php_rdkafka.dll') { Join-Path $phpDir 'ext' } else { $phpDir }
    Copy-Item -LiteralPath $_.FullName -Destination $destination -Force
}
if (!(Test-Path (Join-Path $phpDir 'ext/php_rdkafka.dll'))) { throw 'Published package does not contain php_rdkafka.dll' }

$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
$vsRoot = & $vswhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
$dumpbin = (Get-ChildItem "$vsRoot\VC\Tools\MSVC\*\bin\Hostx64\x64\dumpbin.exe" | Sort-Object FullName | Select-Object -Last 1).FullName
if (!$dumpbin) { throw 'dumpbin was not found' }
$imports = & $dumpbin /imports (Join-Path $phpDir 'librdkafka.dll') 2>&1 | Out-String
if ($LASTEXITCODE -ne 0) { throw 'Could not inspect librdkafka.dll imports' }
$imports | Set-Content (Join-Path $evidence 'librdkafka-imports.txt')
$requiredOpenSsl = @([regex]::Matches($imports, '(?im)^\s*(lib(?:ssl|crypto)-[^\s]+\.dll)\s*$') | ForEach-Object { $_.Groups[1].Value } | Select-Object -Unique)
$report.required_openssl_dlls = $requiredOpenSsl
$report.openssl_present_before_install = @($report.runtime_dlls_before | Where-Object { $_.name -in $requiredOpenSsl })

try {
    $report.probes += Invoke-Probe 'published-normal-path' $originalPath
    $report.probes += Invoke-Probe 'published-isolated-path' $cleanPath
    $baselineFailed = @($report.probes | Where-Object { $_.exit_code -ne 0 }).Count -gt 0
    $report.published_package_passed = !$baselineFailed

    if ($baselineFailed -and $PhpVersion -in @('8.0', '8.1') -and $requiredOpenSsl -contains 'libssl-3-x64.dll') {
        $diagnosticUrl = 'https://downloads.php.net/~windows/php-sdk/deps/vs16/x64/openssl-3.0.22.pl3-vs16-x64.zip'
        $diagnosticZip = Join-Path $env:RUNNER_TEMP 'diagnostic-openssl3.zip'
        $diagnosticDir = Join-Path $env:RUNNER_TEMP 'diagnostic-openssl3'
        Invoke-WebRequest -Uri $diagnosticUrl -OutFile $diagnosticZip
        Expand-Archive -LiteralPath $diagnosticZip -DestinationPath $diagnosticDir
        $added = @()
        foreach ($dll in @('libssl-3-x64.dll', 'libcrypto-3-x64.dll')) {
            $target = Join-Path $phpDir $dll
            if (!(Test-Path $target)) {
                Copy-Item (Join-Path $diagnosticDir "bin/$dll") $target
                $added += $target
            }
        }
        $report.diagnostic_openssl_url = $diagnosticUrl
        $report.diagnostic_added_dlls = $added
        try {
            $report.probes += Invoke-Probe 'diagnostic-with-openssl3' $cleanPath
        } finally {
            $added | ForEach-Object { Remove-Item -LiteralPath $_ -Force }
        }
        $report.probes += Invoke-Probe 'diagnostic-after-removing-openssl3' $cleanPath
    }
    if (!$baselineFailed) {
        & $phpExe -d extension=rdkafka --ri rdkafka 2>&1 | Out-File (Join-Path $evidence 'rdkafka-info.txt')
    }
} finally {
    $env:PATH = $originalPath
    $report | ConvertTo-Json -Depth 10 | Set-Content (Join-Path $evidence 'report.json')
    $summary = @("### PHP $PhpVersion $ThreadSafety / rdkafka $ExtensionVersion", '', "Published ZIP: $url", '', '| Probe | Exit code |', '|---|---|')
    foreach ($probe in $report.probes) { $summary += "| $($probe.name) | $($probe.exit_code) |" }
    $summary | Add-Content $env:GITHUB_STEP_SUMMARY
}
if ($baselineFailed) { throw 'Published rdkafka package failed to load; see the probes and OpenSSL diagnostics in the evidence artifact.' }
