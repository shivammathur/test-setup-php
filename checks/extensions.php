<?php
$failed = false;
foreach (explode(',', getenv('EXPECTED_EXTENSIONS')) as $extension) {
    $extension = trim($extension);
    if (!extension_loaded($extension)) {
        fwrite(STDERR, "$extension missing\n");
        $failed = true;
        continue;
    }
    echo $extension, ' ', phpversion($extension), " loaded\n";
    switch ($extension) {
        case 'geos':
            $reader = new GEOSWKTReader();
            $point = $reader->read('POINT (1 2)');
            if ($point->getX() != 1 || $point->getY() != 2) { throw new Exception('GEOS geometry failed'); }
            break;
        case 'msgpack':
            $value = array('answer' => 42, 'text' => 'roundtrip');
            if (msgpack_unpack(msgpack_pack($value)) !== $value) { throw new Exception('msgpack roundtrip failed'); }
            break;
        case 'imagick':
            $image = new Imagick();
            $image->newImage(2, 2, 'white');
            $image->setImageFormat('png');
            if (strlen($image->getImagesBlob()) < 8) { throw new Exception('Imagick PNG generation failed'); }
            $image->clear();
            break;
        case 'redis':
            $redis = new Redis();
            if ($redis->isConnected()) { throw new Exception('Unexpected Redis state'); }
            break;
        case 'pdo_ibm':
        case 'pdo_cubrid':
            if (!in_array(substr($extension, 4), PDO::getAvailableDrivers(), true)) { throw new Exception('PDO driver missing'); }
            break;
        case 'ibm_db2':
            if (!function_exists('db2_connect')) { throw new Exception('Db2 API missing'); }
            break;
        case 'cubrid':
            if (!function_exists('cubrid_connect')) { throw new Exception('CUBRID API missing'); }
            break;
    }
}
exit($failed ? 1 : 0);
