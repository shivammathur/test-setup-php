<?php

function check(bool $value, string $message): void {
    if (!$value) {
        throw new RuntimeException($message);
    }
}

$dsn = 'host=localhost hostaddr=127.0.0.1 port=55432 dbname=postgres sslmode=verify-full connect_timeout=5';
$pg = pg_connect($dsn);
check($pg instanceof PgSql\Connection, 'ext/pgsql connection failed');
$version = pg_version($pg);
check($version['client'] === '16.16', 'Unexpected ext/pgsql client version');
$result = pg_query_params($pg, 'SELECT $1::int + 1, ssl FROM pg_stat_ssl WHERE pid = pg_backend_pid()', ['41']);
check(pg_fetch_row($result) === ['42', 't'], 'Parameterized query over TLS failed');
$binary = "PHP\x00Win\xff";
$escaped = pg_escape_bytea($pg, $binary);
check(pg_unescape_bytea($escaped) === $binary, 'bytea round trip failed');
pg_close($pg);

$pdo = new PDO('pgsql:host=localhost;port=55432;dbname=postgres;sslmode=verify-full');
check($pdo->getAttribute(PDO::ATTR_CLIENT_VERSION) === '16.16', 'Unexpected PDO client version');
check($pdo->query('SELECT ssl::int FROM pg_stat_ssl WHERE pid = pg_backend_pid()')->fetchColumn() == 1, 'PDO TLS check failed');
$pdo->exec('CREATE TEMP TABLE libpq_check (value text)');
$pdo->beginTransaction();
$insert = $pdo->prepare('INSERT INTO libpq_check VALUES (?)');
$insert->execute(["PHP's Windows build"]);
check($pdo->query('SELECT value FROM libpq_check')->fetchColumn() === "PHP's Windows build", 'PDO parameter round trip failed');
$pdo->rollBack();
check((int) $pdo->query('SELECT count(*) FROM libpq_check')->fetchColumn() === 0, 'PDO rollback failed');
echo json_encode(['php' => PHP_VERSION, 'client' => $version['client'], 'server' => $version['server'],
    'pgsql_tls' => true, 'pdo_tls' => true], JSON_THROW_ON_ERROR), PHP_EOL;
