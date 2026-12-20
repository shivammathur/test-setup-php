$ErrorActionPreference = 'Stop'
. ./src/scripts/tools/add_tools.ps1
foreach ($file in [IO.Directory]::EnumerateFiles("$PWD/src/scripts/win32", '*.ps1', 'AllDirectories')) { . $file }
$bin_dir = (New-Item -Type Directory -Path "$env:RUNNER_TEMP\prefetched-tools").FullName
$php_dir = $bin_dir
$tick = 'OK'
$cross = 'FAIL'
$script:requests = @()
function Invoke-WebRequest($Uri,$UserAgent,$OutFile,[switch]$Passthru) {
  $script:requests += $Uri
  throw 'No network in this test'
}
function Add-ToProfile {}
function Add-ToolsHelper {}
function Get-ToolVersion {return '1.6.0'}
function Add-Log($mark,$name,$message) { Write-Host $mark $name $message }
$a='https://example.test/latest/Tool.phar'
$b='https://example.test/latest/tool.phar'
$failed='https://example.test/latest/unavailable.phar'
$first=[byte[]](70,71,72)
$second=[byte[]](65,66,67)
$hash=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($first))
Receive-ToolDownload $a ([Threading.Tasks.Task]::FromResult($first))
Receive-ToolDownload $b ([Threading.Tasks.Task]::FromResult($second))
Receive-ToolDownload $failed ([Threading.Tasks.Task]::FromException([Exception]::new('HTTP failure')))
if ($prefetched_tools.Count -ne 2) {throw 'Wrong number of results'}
Add-Tool $a alpha -Checksum "sha256:$hash"
if ($requests.Count -or (Get-FileHash "$bin_dir\alpha").Hash -ne $hash -or $prefetched_tools.Count -ne 1) { throw 'First download' }
Add-Tool "$failed,$b" beta
if ($requests.Count -ne 1 -or $requests[0] -ne $failed -or (Get-Content "$bin_dir\beta" -Raw) -cne 'ABC') {throw 'Wrong fallback or bytes'}
Receive-ToolDownload $a ([Threading.Tasks.Task]::FromResult($second))
Add-Tool $a alpha -Checksum "sha256:$hash"
if ((Get-FileHash "$bin_dir\alpha").Hash -ne $hash -or $prefetched_tools.Count) { throw 'Bad checksum not rejected' }
$pie_url=$b
$pie_client=[Net.Http.HttpClient]::new()
$pie_download=[Threading.Tasks.Task]::FromResult($second)
Add-ImplicitPie
if ($requests.Count -ne 1 -or !$pie_path -or (Get-Content $pie_path -Raw) -cne 'ABC' -or $prefetched_tools.Count) {throw 'Implicit PIE failed'}
