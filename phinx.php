<?php

$db = parse_ini_file(__DIR__ . '/config/private.ini', true)['db'];

return [
    'paths' => [
        'migrations' => __DIR__ . '/db/migrations',
        'seeds' => __DIR__ . '/db/seeds',
    ],
    'environments' => [
        'default_migration_table' => 'phinxlog',
        'default_environment' => 'staging',
        'staging' => [
            'adapter' => 'mysql',
            'host' => $db['hostname'],
            'name' => $db['database'],
            'user' => $db['username'],
            'pass' => $db['password'],
            'port' => $db['port'],
            'charset' => 'utf8mb4',
        ],
    ],
];
