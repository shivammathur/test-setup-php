<?php
// Send a request to the deployed FPM pool and verify that it matches the CLI.
$target = '/tmp/php-fpm-check-' . bin2hex(random_bytes(8)) . '.php';
file_put_contents($target, '<?php echo "fpm|",PHP_VERSION,"|",PHP_SAPI,"|",PHP_ZTS,"|",getmypid();');
chmod($target, 0644);
register_shutdown_function(static function () use ($target) { unlink($target); });
$socket = stream_socket_client("unix:///run/php/php" . getenv('PHP_VERSION') . "-fpm.sock", $errno, $errstr, 3);
if (!$socket) throw new RuntimeException($errstr);
stream_set_timeout($socket, 5);
function sendRecord($socket, $type, $body = '') {
    fwrite($socket, pack("CCnnCC", 1, $type, 1, strlen($body), 0, 0) . $body);
}
sendRecord($socket, 1, pack("nCxxxxx", 1, 0));
$params = '';
foreach (['SCRIPT_FILENAME' => $target, 'SCRIPT_NAME'=>'/test.php', 'REQUEST_METHOD'=>'GET', 'SERVER_PROTOCOL'=>'HTTP/1.1'] as $key=>$value) {
    $params .= chr(strlen($key)).chr(strlen($value)).$key.$value;
}
sendRecord($socket, 4, $params);
sendRecord($socket, 4);
sendRecord($socket, 5);
$reply = stream_get_contents($socket);
if (!str_contains($reply, 'fpm|'.PHP_VERSION.'|fpm-fcgi|'.PHP_ZTS.'|')) {
    throw new RuntimeException("Invalid FastCGI response ".bin2hex($reply));
}
echo 'Verified response from PHP-FPM ',PHP_VERSION,PHP_EOL;
