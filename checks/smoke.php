<?php
$name = $argv[1];
$module = ['pecl_http' => 'http', 'pcsc' => 'PC/SC', 'seaslog' => 'SeasLog', 'judy' => 'Judy', 'luasandbox' => 'LuaSandbox'][$name] ?? $name;
function check(bool $condition, string $message): void {
    if (!$condition) throw new RuntimeException($message);
}
check(PHP_MAJOR_VERSION === 8 && PHP_MINOR_VERSION === 6, 'Expected PHP 8.6');
check(PHP_INT_SIZE === 8, 'Expected x64 PHP');
check((bool) PHP_ZTS === (getenv('EXPECTED_TS') === 'ts'), 'Wrong thread safety');
check(extension_loaded($module), "$module did not load");
$reflection = new ReflectionExtension($module);
$functions = array_keys($reflection->getFunctions());
$classes = $reflection->getClassNames();
file_put_contents('results/runtime-before.json', json_encode(['extension' => $name, 'version' => $reflection->getVersion(), 'php' => PHP_VERSION, 'functions' => $functions, 'classes' => $classes], JSON_PRETTY_PRINT | JSON_THROW_ON_ERROR));
foreach ($reflection->getFunctions() as $function) $function->getParameters();
foreach ($reflection->getClasses() as $class) {
    foreach ($class->getMethods() as $method) $method->getParameters();
}
$behavior = true;
$value = ['php' => '8.6', 'values' => [1, 2, 3], 'text' => str_repeat('smoke ', 50)];
$text = json_encode($value, JSON_THROW_ON_ERROR);
switch ($name) {
    case 'apcu': apcu_store('smoke', $value); check(apcu_fetch('smoke') === $value, 'APCu round trip'); break;
    case 'ast': check(ast\parse_code('<?php echo 42;', max(ast\get_supported_versions())) instanceof ast\Node, 'AST parse'); break;
    case 'brotli': check(brotli_uncompress(brotli_compress($text)) === $text, 'Brotli round trip'); break;
    case 'decimal': check((string) Decimal\Decimal::valueOf('1.25')->add('2.50') === '3.75', 'Decimal arithmetic'); break;
    case 'ds': check((new Ds\Seq($value['values']))->toArray() === $value['values'], 'Sequence round trip'); break;
    case 'ev': check(is_numeric(Ev::time()), 'Event loop clock'); break;
    case 'event': check((new EventBase())->getMethod() !== '', 'Event base'); break;
    case 'hrtime':
        class SmokeWatch extends HRTime\StopWatch { public string $label = 'ready'; }
        $watch = new SmokeWatch();
        check($watch->label === 'ready', 'Inherited declared properties');
        check($watch->getElapsedTime() === $watch->getElapsedTime(HRTime\Unit::SECOND), 'Default timer units');
        $watch->start(); usleep(1000); $watch->stop();
        check(!$watch->isRunning() && $watch->getElapsedTicks() > 0, 'Stopwatch elapsed ticks');
        check((new ReflectionMethod(HRTime\PerformanceCounter::class, 'getTicksSince'))->getNumberOfRequiredParameters() === 1, 'Counter argument metadata');
        unset($watch); break;
    case 'igbinary': check(igbinary_unserialize(igbinary_serialize($value)) === $value, 'Igbinary round trip'); break;
    case 'imagick': $im = new Imagick(); $im->newImage(8, 8, 'red', 'png'); check(strlen($im->getImageBlob()) > 0, 'Image encode'); $im->clear(); break;
    case 'imap': check(imap_utf8('=?UTF-8?B?c21va2U=?=') === 'smoke', 'IMAP MIME decode'); break;
    case 'lzf': check(lzf_decompress(lzf_compress($text)) === $text, 'LZF round trip'); break;
    case 'mailparse': $m = mailparse_msg_create(); check(mailparse_msg_parse($m, "Subject: smoke\r\n\r\nbody\r\n"), 'Mail parse'); mailparse_msg_free($m); break;
    case 'memcache': check(new Memcache() instanceof Memcache, 'Memcache client'); break;
    case 'memcached': check(new Memcached() instanceof Memcached, 'Memcached client'); break;
    case 'msgpack': check(msgpack_unpack(msgpack_pack($value)) === $value, 'MessagePack round trip'); break;
    case 'oci8': check(oci_client_version() !== '', 'Oracle client library'); break;
    case 'operator':
        class SmokeNumber {
            public function __construct(public int $value) {}
            public function __add($other) { return $this->value + $other; }
            public function __mul($other) { return $this->value * $other; }
        }
        $number = new SmokeNumber(6);
        check($number + 2 === 8 && $number * 7 === 42, 'Overloaded arithmetic');
        check(1 + 2 === 3, 'Native arithmetic'); break;
    case 'parallel': $r = new parallel\Runtime(); check($r->run(static fn() => 42)->value() === 42, 'Parallel task'); $r->close(); break;
    case 'pdo_ibm': check(in_array('ibm', PDO::getAvailableDrivers(), true), 'PDO IBM registration'); break;
    case 'pdo_oci': check(in_array('oci', PDO::getAvailableDrivers(), true), 'PDO OCI registration'); break;
    case 'pdo_sqlsrv': check(in_array('sqlsrv', PDO::getAvailableDrivers(), true), 'PDO SQLSRV registration'); break;
    case 'pecl_http': check((new http\Message("HTTP/1.1 200 OK\r\nContent-Length: 0\r\n\r\n"))->getResponseCode() === 200, 'HTTP parse'); break;
    case 'phalcon': check((new Phalcon\Support\Version())->get() !== '', 'Phalcon version'); break;
    case 'protobuf':
        $duration = (new Google\Protobuf\Duration())->setSeconds(123)->setNanos(456);
        $decoded = new Google\Protobuf\Duration();
        $decoded->mergeFromString($duration->serializeToString());
        check($decoded->getSeconds() === 123 && $decoded->getNanos() === 456, 'Protobuf binary round trip');
        $decodedJson = new Google\Protobuf\Duration();
        $decodedJson->mergeFromJsonString($duration->serializeToJsonString());
        check($decodedJson->getSeconds() === 123 && $decodedJson->getNanos() === 456, 'Protobuf JSON round trip'); break;
    case 'rdkafka': $c = new RdKafka\Conf(); $c->set('client.id', 'php86-smoke'); check(is_array($c->dump()), 'Kafka configuration'); break;
    case 'redis': check(new Redis() instanceof Redis, 'Redis client'); break;
    case 'simdjson': check(simdjson_decode($text, true) === $value, 'SIMD JSON parse'); break;
    case 'sync': $m = new SyncMutex(); check($m->lock(1000) && $m->unlock(), 'Mutex lock/unlock'); break;
    case 'timezonedb': check(DateTimeZone::listIdentifiers() !== [], 'Timezone database'); break;
    case 'uv': check(uv_default_loop() !== false, 'UV default loop'); break;
    case 'var_representation': check(eval('return ' . var_representation($value) . ';') === $value, 'Value representation'); break;
    case 'xdebug': check(is_array(xdebug_info('mode')), 'Xdebug modes'); break;
    case 'xmlrpc': check(xmlrpc_decode(xmlrpc_encode($text)) === $text, 'XML-RPC round trip'); break;
    case 'yaf':
        check((new ReflectionMethod(Yaf_Application::class, 'environ'))->getNumberOfParameters() === 0, 'Yaf method argument count');
        $config = new Yaf_Config_Simple(['smoke' => 42]);
        check($config->get('smoke') === 42 && $config->count() === 1, 'Yaf config access');
        check((new Yaf_Request_Simple('CLI', 'Index', 'Index', 'index'))->getMethod() === 'CLI', 'Yaf request construction'); break;
    case 'yaml': check(yaml_parse(yaml_emit($value)) === $value, 'YAML round trip'); break;
    case 'zip': $path = tempnam(sys_get_temp_dir(), 'smoke'); $z = new ZipArchive(); check($z->open($path, ZipArchive::OVERWRITE) === true, 'ZIP create'); check($z->addFromString('smoke.txt', $text) && $z->close(), 'ZIP write'); check($z->open($path) === true && $z->getFromName('smoke.txt') === $text, 'ZIP read'); $z->close(); unlink($path); break;
    case 'zstd': check(zstd_uncompress(zstd_compress($text)) === $text, 'Zstd round trip'); break;
    default: $behavior = false;
}
echo json_encode(['extension' => $name, 'module' => $module, 'version' => $reflection->getVersion(), 'php' => PHP_VERSION, 'zts' => PHP_ZTS, 'bits' => PHP_INT_SIZE * 8, 'functions' => count($functions), 'classes' => count($classes), 'behavior_check' => $behavior, 'status' => 'pass'], JSON_PRETTY_PRINT | JSON_THROW_ON_ERROR), "\n";
