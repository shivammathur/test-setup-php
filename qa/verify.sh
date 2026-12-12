#!/usr/bin/env bash
set -eo pipefail
php -v
php --ini
php -m
# shellcheck disable=SC2016
php -r '
$v = preg_replace("~-\d+\+(ubuntu|debsuryorg).*$~", "", PHP_VERSION);
if ($v !== getenv("REPORTED")) throw new Exception("Version ".PHP_VERSION." differs from ".getenv("REPORTED"));
if (getenv("EXPECTED") !== "pre" && strpos($v, getenv("EXPECTED").".") !== 0) exit(2);
if ((bool)PHP_ZTS !== (getenv("THREAD") === "zts")) exit(3);
if (ini_get("post_max_size") !== "256M") exit(4);
if (getenv("KIND") === "packages") {
  $db = new SQLite3(":memory:");
  if ($db->querySingle("SELECT 42") !== 42 || !(new Redis() instanceof Redis)) exit(5);
}
echo "RUNTIME ", $v, " ZTS=", PHP_ZTS, "\n";'
if [[ "$KIND" == packages || "$KIND" == debugsym ]]; then
  dpkg-query -W -f='${Package} ${Version} ${Architecture}\n' "php$EXPECTED-cli" "php$EXPECTED-dev"
  dpkg-query -W -f='${Status}\n' "php$EXPECTED-cli" | grep 'install ok installed'
  if [[ "$KIND" == debugsym ]]; then
    dpkg-query -W -f='${Status}\n' "php$EXPECTED-cli-dbgsym" | grep 'install ok installed'
  fi
  bash qa/candidates.sh
fi
if [[ "$KIND" == *asan* ]]; then
  readelf -Ws "$(command -v php)" | grep '__asan_init' > /dev/null
fi
sudo apt-get check
sudo apt-get --simulate --no-install-recommends install curl > /dev/null
