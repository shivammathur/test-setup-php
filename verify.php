<?php

if (PHP_VERSION !== '8.4.29' || extension_loaded('xdebug') || extension_loaded('pcov')) {
    throw new RuntimeException('Unexpected PHP version or coverage driver');
}
foreach (['xml', 'gd', 'imagick', 'curl', 'mysqli', 'pdo_mysql', 'bcmath', 'mbstring'] as $extension) {
    if (!extension_loaded($extension)) {
        throw new RuntimeException('Missing extension ' . $extension);
    }
}
