<?php
$extension = str_replace('-beta', '', getenv('EXPECTED_EXTENSION'));
if (!extension_loaded($extension)) { fwrite(STDERR, "$extension missing\n"); exit(1); }
echo $extension, ' ', phpversion($extension), " loaded\n";
if ($extension === 'msgpack') {
 $data = array('answer' => 42);
 if (msgpack_unpack(msgpack_pack($data)) !== $data) { exit(1); }
} elseif ($extension === 'imagick') {
 $image = new Imagick(); $image->newImage(2, 2, 'white'); $image->setImageFormat('png');
 $blob = $image->getImagesBlob();
 if (substr($blob, 0, 8) !== "\x89PNG\r\n\x1a\n") { exit(1); }
 echo "PNG signature verified\n";
} elseif ($extension === 'redis') {
 if (phpversion('redis') !== '6.3.0') { fwrite(STDERR, "Expected stable Redis 6.3.0\n"); exit(1); }
 $redis = new Redis(); if ($redis->isConnected()) { exit(1); }
}
