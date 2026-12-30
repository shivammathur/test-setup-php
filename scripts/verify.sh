#!/usr/bin/env bash
set -euo pipefail
file="$RUNNER_TEMP/php-darwin-install-$1"
if [[ $1 == cold || -e "$file.time" ]]; then
  hash=$(shasum -a 256 "$file.sh" | cut -d' ' -f1)
  test "$hash" = "$(jq -er --arg v "$PHP_VERSION" '.[$v]' scripts/installers.json)"
  printf 'INSTALLER %s %s %s %s %s\n' "$1" "$PHP_VERSION" "$(uname -m)" "$(cat "$file.time")" "$hash"
  grep 'Installed PHP' "$file.log" |tail -2 || true
fi
bash .cache-tools/scripts/tests/e2e/setup-php.test.sh
