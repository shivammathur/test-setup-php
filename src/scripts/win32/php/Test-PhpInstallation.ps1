Function Test-PhpInstallation($Context) {
  $php = Get-Php -Path $Context.PhpDir
  if (!$php -or $php.MajorMinorVersion -ne $Context.Version -or
      $php.ThreadSafe -ne $Context.ThreadSafe -or $php.Architecture -ne $Context.Architecture) {
    throw "Could not setup PHP $($Context.Version) $($Context.Architecture) with the requested thread safety"
  }
  return $php
}
