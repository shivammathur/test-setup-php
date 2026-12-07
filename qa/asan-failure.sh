#!/usr/bin/env bash
set -eo pipefail
. /etc/os-release
. action/src/scripts/unix.sh
. <(sed '/^# Variables/,$d' action/src/scripts/linux.sh)
series=$(php -n -r 'echo PHP_MAJOR_VERSION, ".", PHP_MINOR_VERSION;')
[[ "$(php -n -r 'echo PHP_EXTENSION_DIR;')" != *-asan ]]
work=$(mktemp -d)
for requested in pre "$series"; do
  for builder_status in 0 42; do
    : > "$work/calls"
    if (
      export GITHUB_ENV="$work/env"
      version=$requested asan=true fail_fast=false
      check_ppa() { :; }
      read_env
      run_script() { echo "$*" >> "$work/calls"; return "$builder_status"; }
      setup_php
    ) > "$work/log" 2>&1; then cat "$work/log"; exit 1; fi
    grep -Fx "php-builder $runner_kind $series release nts asan" "$work/calls"
    if [[ "$builder_status" = 42 ]]; then grep -F 'Could not install' "$work/log"; else grep -F 'active PHP CLI' "$work/log"; fi
  done
done
