#!/usr/bin/env bash
set -eo pipefail
. /etc/os-release
. action/src/scripts/unix.sh
. <(sed '/^# Variables$/,$d' action/src/scripts/linux.sh)
version=$(php -nr 'echo PHP_MAJOR_VERSION, ".", PHP_MINOR_VERSION;')
php -nr 'exit(PHP_ZTS ? 1 : 0);'
php-config --extension-dir
update=true
runner=github
debug=release
fail_fast=false
use_builds_cache=false
run_script() { return 1; }
for pair in 'zts -' 'nts asan' 'zts asan'; do
  read -r ts asan <<< "$pair"
  asan=${asan%-}
  echo "Checking $ts $asan"
  if (setup_php) > "$RUNNER_TEMP/result" 2>&1; then exit 1; fi
  cat "$RUNNER_TEMP/result"
  grep -Fq "Could not setup the requested PHP $version build" "$RUNNER_TEMP/result"
done
