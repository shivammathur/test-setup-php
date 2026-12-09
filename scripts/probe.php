<?php
if (!extension_loaded('rdkafka')) {
    fwrite(STDERR, "rdkafka is not loaded\n");
    exit(10);
}
if (phpversion('rdkafka') !== getenv('EXPECTED_RDKAFKA')) {
    fwrite(STDERR, 'Unexpected rdkafka version: ' . phpversion('rdkafka') . "\n");
    exit(11);
}
$conf = new RdKafka\Conf();
$conf->set('log_level', '0');
$conf->set('security.protocol', 'ssl');
$producer = new RdKafka\Producer($conf);
echo json_encode([
    'php' => PHP_VERSION,
    'rdkafka' => phpversion('rdkafka'),
    'thread_safety' => PHP_ZTS ? 'ts' : 'nts',
    'bits' => PHP_INT_SIZE * 8,
    'openssl' => defined('OPENSSL_VERSION_TEXT') ? OPENSSL_VERSION_TEXT : null,
    'ssl_producer_created' => true,
], JSON_PRETTY_PRINT), "\n";
