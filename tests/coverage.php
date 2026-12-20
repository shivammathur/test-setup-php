<?php
$driver = $argv[1];
if (extension_loaded('xdebug') !== (strpos($driver, 'xdebug') === 0) ||
    extension_loaded('pcov') !== ($driver === 'pcov')) {
    throw new Exception('Wrong driver for ' . $driver);
}
if ($driver === 'none') {
    $status = opcache_get_status(false);
    if (ini_get('opcache.jit') !== 'tracing' || ini_get('opcache.jit_buffer_size') !== '64M' ||
        empty($status['jit']['on'])) throw new Exception('JIT is not running');
    exit(0);
}
$fixture = realpath('api/answer.php');
if ($driver === 'pcov') {
    if (ini_get('pcov.directory') !== 'api') throw new Exception('Wrong PCOV directory');
    pcov\start();
    require $fixture;
    pcov\stop();
    $lines = pcov\collect();
} else {
    if ($driver === 'xdebug2' && version_compare(phpversion('xdebug'), '3.0.0', '>=')) {
        throw new Exception('Expected Xdebug 2');
    }
    if ($driver === 'xdebug' && ini_get('xdebug.mode') !== 'develop,coverage') {
        throw new Exception('Quoted INI value was split');
    }
    xdebug_start_code_coverage();
    require $fixture;
    $lines = xdebug_get_code_coverage();
    xdebug_stop_code_coverage();
}
if (!isset($lines[$fixture][3]) || $lines[$fixture][3] < 1) throw new Exception('No execution data for ' . $fixture);
echo $driver, ' recorded the executed line', PHP_EOL;
