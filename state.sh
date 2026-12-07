#!/usr/bin/env bash
set -eo pipefail
shopt -s nullglob
stage=$1
. /etc/os-release
if [[ $stage = prepare ]]; then
  sudo rm -f /etc/apt/sources.list.d/{ondrej-ubuntu-php-jammy,ondrej-php,sp-php,sp-ubuntu-php-jammy,php}.{list,sources} /tmp/sp_update
  if [[ $START = launchpad ]]; then
    # Seed the exact source, key, and indexes installed by a released Launchpad cache.
    tail=
    [[ $(dpkg --print-architecture) != arm64 ]] || tail=_arm64
    curl -fsSL --retry 2 "https://github.com/shivammathur/php-ubuntu/releases/download/builds/php_7.4-nts+ubuntu22.04$tail.tar.zst" -o "$RUNNER_TEMP/launchpad.zst"
    tar -I zstd -tf "$RUNNER_TEMP/launchpad.zst" > "$RUNNER_TEMP/launchpad-files"
    grep -E '^\./(etc/apt/sources.list.d/ondrej-ubuntu-php-jammy.list|usr/share/keyrings/ondrej-php-keyring.gpg|var/lib/apt/lists/[^/]*ondrej_php[^/]*)$' "$RUNNER_TEMP/launchpad-files" > "$RUNNER_TEMP/launchpad-apt"
    sudo tar -I zstd -xf "$RUNNER_TEMP/launchpad.zst" -C / -T "$RUNNER_TEMP/launchpad-apt"
    grep -F 'ppa.launchpadcontent.net/ondrej/php/ubuntu' /etc/apt/sources.list.d/ondrej-ubuntu-php-jammy.list
    if [[ $(dpkg --print-architecture) = arm64 ]]; then
      echo 'Acquire::https::Proxy::packages.sury.org "http://127.0.0.1:9/";' | sudo tee /etc/apt/apt.conf.d/99-test-primary-offline
    fi
  fi
  if dpkg-query -W -f='${db:Status-Abbrev}' "php$SERIES-gnupg" 2>/dev/null | grep -q '^ii'; then
    sudo apt-get -y remove "php$SERIES-gnupg"
  fi
  exit 0
fi
file=$(find staged -maxdepth 1 -name "php_$SERIES-nts+*.tar.zst" -printf '%f')
count=$(grep -Fc "GET /$file HTTP/1.1\" 200" "$RUNNER_TEMP/cache-http.log" || true)
sources=(/etc/apt/sources.list.d/*.{list,sources})
lp=$(grep -El '^[^#].*(launchpad(content)?\.net|ppa\.setup-php\.com)/ondrej/php' "${sources[@]}" | wc -l || true)
sury=$(grep -El '^[^#].*(packages\.sury\.org/php|ppa\.setup-php\.com/sury)' "${sources[@]}" | wc -l || true)
php -r 'if (PHP_MAJOR_VERSION.".".PHP_MINOR_VERSION !== getenv("SERIES") || (int)(new PDO("sqlite::memory:"))->query("select 42")->fetchColumn() !== 42) exit(1);'
rev=$(dpkg-query -W -f='${Version}' "php$SERIES-cli")
[[ $rev = *+debsuryorg* ]]
test "$sury" -eq 1
source_file=/etc/apt/sources.list.d/php.list
grep -F debsuryorg-archive-keyring.gpg "$source_file"
if [[ $(dpkg --print-architecture) = arm64 && ( $stage = cache || $ACTION = 2.40.0 || $START = launchpad ) ]]; then
  grep -F ppa.setup-php.com/sury/ "$source_file"
else
  grep -F packages.sury.org/php/ "$source_file"
fi
if [[ $stage = cache ]]; then
  test "$count" -eq 1
  if php -r 'exit(extension_loaded("gnupg") ? 0 : 1);' || [[ -f $(php-config --extension-dir)/gnupg.so ]]; then echo 'Test requires an uncached extension'; exit 1; fi
  printf '%s' "$rev" > "$RUNNER_TEMP/cli-before"
  sudo rm -f /tmp/sp_update
else
  php -r '$g=new gnupg(); if (!($g instanceof gnupg)) exit(1);'
  extrev=$(dpkg-query -W -f='${Version}' "php$SERIES-gnupg")
  [[ $extrev = *+debsuryorg* ]]
  test "$rev" = "$(cat "$RUNNER_TEMP/cli-before")"
  sudo apt-get check
fi
echo "COMPAT series=$SERIES start=$START action=$ACTION stage=$stage restores=$count launchpad=$lp sury=$sury cli=$rev gnupg=${extrev:-absent}" | tee -a "$GITHUB_STEP_SUMMARY"
