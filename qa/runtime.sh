#!/usr/bin/env bash
set -eu
[[ "$ACTION_OUTCOME" == success && "$PHP_OUTPUT" == 8.2.* ]]
php -r '
$v = PHP_VERSION;
$db = new SQLite3(":memory:");
$r = new Redis();
printf("PHP %s, Redis %s, SQLite %s\n", $v, phpversion("redis"), SQLite3::version()["versionString"]);
exit($v === getenv("PHP_OUTPUT") && $db->querySingle("SELECT 42") === 42 && $r instanceof Redis ? 0 : 1);'
