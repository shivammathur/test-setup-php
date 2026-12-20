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
