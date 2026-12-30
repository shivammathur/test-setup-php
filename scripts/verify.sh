#!/usr/bin/env bash
set -euo pipefail
file="$RUNNER_TEMP/php-darwin-install-$1"
if [[ $1 == cold || -e "$file.time" ]]; then
  hash=$(shasum -a 256 "$file.sh" | cut -d' ' -f1)
  if [[ $RELEASE == before ]]; then
    cmp "$file.sh" "before-$PHP_VERSION.sh"
  else
    test "$hash" = "$(jq -er --arg v "$PHP_VERSION" '.[$v]' scripts/installers.json)"
  fi
  printf 'INSTALLER %s %s %s %s %s\n' "$1" "$PHP_VERSION" "$(uname -m)" "$(cat "$file.time")" "$hash"
  grep 'Installed PHP' "$file.log" |tail -2 || true
fi
bash .cache-tools/scripts/tests/e2e/setup-php.test.sh
if [[ "$PHP_DARWIN_REQUIRE_PACKS" = true && $1 = warm ]]; then
  php -r 'exit(extension_loaded("raphf") || extension_loaded("uploadprogress") ? 1 : 0);'
  shasum -a 256 "$(command -v php)" "$(command -v php-config)" > "$RUNNER_TEMP/runtime.sha"
  for ext in raphf uploadprogress; do
    test ! -d "$(brew --prefix)/opt/$ext@$PHP_VERSION"
  done
fi
