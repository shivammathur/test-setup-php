<?php
$expected = $argv[1];
if (PHP_MAJOR_VERSION . '.' . PHP_MINOR_VERSION !== $expected) {
    throw new Exception('Unexpected PHP version: ' . PHP_VERSION);
}
$windows = PHP_OS_FAMILY === 'Windows';
$extensions = [];
foreach (['pdo_ibm', 'ibm_db2'] as $extension) {
    if (!extension_loaded($extension)) {
        throw new Exception($extension . ' did not load');
    }
    $file = ini_get('extension_dir') . DIRECTORY_SEPARATOR . ($windows ? 'php_' . $extension . '.dll' : $extension . '.so');
    if (!is_file($file)) {
        throw new Exception('Extension binary missing: ' . $file);
    }
    $extensions[$extension] = ['version' => phpversion($extension), 'path' => $file, 'sha256' => hash_file('sha256', $file)];
}
$driver = $windows ? dirname(PHP_BINARY) . '/clidriver/bin/db2cli64.dll' : '/opt/ibm/clidriver/lib/' . (PHP_OS === 'Darwin' ? 'libdb2.dylib' : 'libdb2.so.1');
if (!is_file($driver) || filesize($driver) === 0) {
    throw new Exception('IBM CLI driver missing: ' . $driver);
}
$result = ['php' => PHP_VERSION, 'os' => getenv('TEST_OS'), 'mode' => getenv('TEST_MODE'), 'cache_hit' => getenv('CACHE_HIT'), 'cache_key' => getenv('CACHE_KEY'), 'extensions' => $extensions, 'driver' => ['path' => $driver, 'sha256' => hash_file('sha256', $driver)]];
if (!is_dir('evidence')) {
    mkdir('evidence');
}
$json = json_encode($result, JSON_PRETTY_PRINT | JSON_UNESCAPED_SLASHES);
if (file_put_contents('evidence/binaries.json', $json . PHP_EOL) === false) {
    throw new Exception('Could not save binary evidence');
}
echo $json, PHP_EOL;
