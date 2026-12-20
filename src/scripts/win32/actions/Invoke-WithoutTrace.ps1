# Function to run sensitive code without tracing. Expand tokens inside the script block.
Function Invoke-WithoutTrace([scriptblock]$Script) {
  Set-PSDebug -Off
  $previous_trace = $setup_php_trace
  $setup_php_trace = 0
  try {
    & $Script
  } finally {
    Set-PSDebug -Trace $previous_trace
  }
}
