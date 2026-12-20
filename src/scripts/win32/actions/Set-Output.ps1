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
