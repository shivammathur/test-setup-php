# Ask this PHP process only about the supplied names, including built-in Zend modules.
Function Get-LoadedExtension {
  param([Parameter(Mandatory)][string[]] $Name, [switch] $NoIni)

  $check = 'foreach (array_slice($argv, 2) as $name) {
    if (extension_loaded($name) || extension_loaded($argv[1] . $name)) echo $name, PHP_EOL;
  }'
  $options = @()
  if ($NoIni) { $options += '-n' }
  $loaded = & "$php_dir\php.exe" @options -r $check -- 'Zend ' @Name 2>$null
  if ($LASTEXITCODE -ne 0) { throw 'Could not query loaded PHP extensions' }
  $loaded | Where-Object { $_ -in $Name }
}
