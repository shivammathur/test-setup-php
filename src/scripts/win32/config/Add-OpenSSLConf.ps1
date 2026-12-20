# Function to set OpenSSL config.
Function Add-OpenSSLConf {
  try {
    Set-OpenSSLConf -Target User
  } catch {
    New-Item $php_dir\extras\openssl.cnf -Type File -Force > $null 2>&1
    Set-OpenSSLConf -Path $php_dir\extras\openssl.cnf -Target User
  }
  Add-Env -EnvName OPENSSL_CONF -EnvValue $env:OPENSSL_CONF
}
