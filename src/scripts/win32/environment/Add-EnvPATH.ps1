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
