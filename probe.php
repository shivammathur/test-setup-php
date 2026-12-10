<?php
$stage = $argv[1];
$dir = __DIR__ . '/results/' . $stage;
if (!is_dir($dir)) mkdir($dir, 0777, true);
$result = array('php' => PHP_VERSION, 'zts' => (bool) PHP_ZTS, 'stage' => $stage, 'loaded' => extension_loaded('imagick'), 'formats' => array(), 'checks' => array());
if ($result['loaded']) {
    $result['imagick'] = phpversion('imagick');
    $result['imagemagick'] = Imagick::getVersion();
    $result['formats'] = Imagick::queryFormats();
    foreach (array('PNG', 'JPEG', 'GIF', 'TIFF', 'BMP') as $format) {
        try {
            $image = new Imagick();
            $image->newImage(16, 12, 'red');
            $image->setImageFormat($format);
            $file = $dir . '/sample.' . strtolower($format);
            if (!$image->writeImage($file)) throw new Exception('writeImage failed');
            $image->clear();
            $image->readImage($file);
            if ($image->getImageWidth() !== 16 || $image->getImageHeight() !== 12) throw new Exception('Incorrect dimensions');
            $result['checks'][$format] = array('ok' => true, 'bytes' => filesize($file), 'sha256' => hash_file('sha256', $file), 'format' => $image->getImageFormat());
            $image->clear();
        } catch (Exception $e) {
            $result['checks'][$format] = array('ok' => false, 'error' => $e->getMessage());
        }
    }
}
$result['ok'] = $result['loaded'] && count($result['checks']) === 5;
foreach ($result['checks'] as $check) $result['ok'] = $result['ok'] && $check['ok'];
if (getenv('EXPECTED_IMAGICK')) {
    $result['expected_imagick'] = getenv('EXPECTED_IMAGICK');
    $result['ok'] = $result['ok'] && $result['imagick'] === $result['expected_imagick'];
}
$json = json_encode($result);
file_put_contents($dir . '/report.json', $json);
echo $json, PHP_EOL;
exit($result['ok'] ? 0 : 1);
