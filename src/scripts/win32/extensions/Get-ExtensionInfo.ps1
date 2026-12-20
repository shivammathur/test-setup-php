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
