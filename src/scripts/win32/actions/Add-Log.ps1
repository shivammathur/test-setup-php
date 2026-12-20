# Keep logs on the success stream so callers can redirect them.
Function Add-Log($mark, $subject, $message) {
  $color = if ($mark -eq $tick) { 32 } else { 31 }
  "`e[${color};1m$mark `e[0m`e[34;1m$subject `e[0m`e[90;1m$message `e[0m"
  if ($mark -ne $tick -and $env:fail_fast -eq 'true') {
    Write-Error $message -ErrorAction Stop
  }
}
