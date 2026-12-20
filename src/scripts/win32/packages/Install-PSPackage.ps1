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
