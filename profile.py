from pathlib import Path
import sys
root=Path(sys.argv[1])/'src/scripts'
init=r'''
$global:setupClock = [Diagnostics.Stopwatch]::StartNew()
$global:timingFile = "$env:RUNNER_TEMP/setup-stages.txt"
$global:timingBreakpoints = Set-PSBreakpoint -Command Get-VcList,Get-VcRedist,Save-VcRedist,Install-VcRedist,Get-FileFromUrlOrCache,Expand-ArchiveWith7Zip,Get-File,Expand-Archive,Invoke-WebRequest,Remove-Item -Action {
    $frame = (Get-PSCallStack)[1]
    if ($frame.Command -in 'Get-VcList','Get-VcRedist','Save-VcRedist','Install-VcRedist','Get-FileFromUrlOrCache','Expand-ArchiveWith7Zip','Get-File','Expand-Archive','Invoke-WebRequest','Remove-Item') {
        [IO.File]::AppendAllText($global:timingFile, "$($global:setupClock.ElapsedMilliseconds) call $($frame.Command)" + [Environment]::NewLine)
    }
}
'''
def marker(kind,name):
 return '[IO.File]::AppendAllText($global:timingFile, "$($global:setupClock.ElapsedMilliseconds) '+kind+' '+name+'" + [Environment]::NewLine)'
p=root/'win32.ps1'
s=p.read_text().replace('$src = Join-Path',init+'\n'+marker('start','Setup')+'\n$src = Join-Path')
p.write_text(s+'\n'+marker('end','Setup')+'\n')
names='Start-PhpDownloads Initialize-Runner Add-Printf Install-PhpManager Install-PSPackage Start-PhpCAInfo Get-InstalledPhp Install-VcRedistModule Install-PhpBuild Install-PhpFromCache Install-PhpArchive Install-PhpNightly Get-PhpReleaseManifest Receive-PhpCAInfo Add-PhpConfig Get-VerifiedPhp Remove-StaleExtensionDll Enable-LocalExtension Add-PhpCAInfo Add-OpenSSLConf Get-File'.split()
for p in (root/'win32').rglob('*.ps1'):
 if p.stem not in names: continue
 s=p.read_text()
 head,body=s.split('    )\n',1)
 assert 'param (' in head and body.rstrip().endswith('}'),p
 label=p.stem
 if label=='Install-PSPackage':label+='-$package'
 if label=='Get-File':label+='-$([IO.Path]::GetFileName($OutFile))'
 s=head+'    )\n'+marker('start',label)+'\ntry {\n'+body.rstrip()[:-1]+'} finally {\n'+marker('end',label)+'\n}\n}\n'
 p.write_text(s)
def time_lines(file,keys):
 p=root/file
 out=[]
 for line in p.read_text().splitlines():
  label=next((name for prefix,name in keys if line.lstrip().startswith(prefix)),None)
  if label: out.append(marker('start',label))
  out.append(line)
  if label: out.append(marker('end',label))
 p.write_text('\n'.join(out)+'\n')
time_lines('win32/packages/Install-PSPackage.ps1',[('Expand-Archive -Path','Extract-$package'),('[IO.Compression.ZipFile]::Extract','Extract-$package'),('Import-Module $module_path','Import-$package'),('Install-Module -Name','Gallery-$package')])
time_lines('win32/php/Install-PhpFromCache.ps1',[('Install-PhpFromUrl -Url','PhpManagerInstall'),('Set-PhpDownloadCache -Path','SetCache')])
time_lines('win32/php/Install-PhpNightly.ps1',[('& "$php_dir','NightlyScript')])
time_lines('tools/add_tools.ps1',[('$status_code = (Invoke-WebRequest','ToolDownload-$tool'),('[IO.File]::WriteAllBytes($tool_path','ToolPrefetch-$tool'),('Edit-ComposerConfig $tool_path','ComposerConfig')])
