<?php
declare(strict_types=1);

if (ZipArchive::LIBZIP_VERSION !== '1.12.1') {
    throw new RuntimeException('Unexpected libzip runtime version');
}
$payload = str_repeat("An XZ or LZMA entry\0\xff\n", 8192);
foreach ([ZipArchive::CM_XZ, ZipArchive::CM_LZMA] as $method) {
    $file = tempnam(sys_get_temp_dir(), 'zip');
    try {
        $zip = new ZipArchive();
        if ($zip->open($file, ZipArchive::OVERWRITE) !== true
            || !$zip->addFromString('payload', $payload)
            || !$zip->setCompressionName('payload', $method)
            || !$zip->close()) {
            throw new RuntimeException("Could not write ZIP method $method");
        }
        if ($zip->open($file, ZipArchive::RDONLY) !== true
            || $zip->statName('payload')['comp_method'] !== $method
            || $zip->getFromName('payload') !== $payload
            || !$zip->close()) {
            throw new RuntimeException("Could not round-trip ZIP method $method");
        }
    } finally {
        unlink($file);
    }
}
echo "Verified ZIP LZMA and XZ round trips\n";
