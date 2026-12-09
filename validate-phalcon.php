<?php
$major = getenv('PHALCON_MAJOR');
if (!extension_loaded('phalcon') || substr(phpversion('phalcon'), 0, 1) !== $major) {
    throw new RuntimeException('Missing or incorrect Phalcon version');
}
if ($major === '4' && !extension_loaded('psr')) {
    throw new RuntimeException('Required PSR dependency is missing');
}
var_dump(new class(new Phalcon\Di\FactoryDefault) extends Phalcon\Mvc\Model {});
echo 'phalcon ', phpversion('phalcon'), ' loaded', PHP_EOL;
if (extension_loaded('psr')) {
    echo 'psr ', phpversion('psr'), ' loaded', PHP_EOL;
}
