#!/usr/bin/env bash
set -euo pipefail
shasum -a 256 -c "$RUNNER_TEMP/runtime.sha"
prefix=$(brew --prefix)
extdir=$(php-config --extension-dir)
for ext in raphf uploadprogress; do
  keg="$prefix/opt/$ext@$PHP_VERSION"
  test -e "$keg/INSTALL_RECEIPT.json"
  jq -e '.source.tap == "shivammathur/extensions" or .source.tap == "shivammathur/homebrew-extensions"' "$keg/INSTALL_RECEIPT.json"
  cmp "$keg/$ext.so" "$extdir/$ext.so"
  php --ri "$ext" >/dev/null
  printf 'TAP %s %s %s\n' "$ext" "$(jq -r '.source.tap' "$keg/INSTALL_RECEIPT.json")" "$(jq -r '.poured_from_bottle' "$keg/INSTALL_RECEIPT.json")"
done
php -r 'exit(extension_loaded("raphf") && extension_loaded("uploadprogress") && function_exists("uploadprogress_get_info") ? 0 : 1);'
# Audit the two extra tap formulae separately from the cache-only PHP checks.
brew info --installed --json=v2 | jq -e --arg v "$PHP_VERSION" --argjson started "$(cat "$RUNNER_TEMP/php-darwin-e2e-started-at.txt")" '
  [.formulae[] | .name as $name | .installed[] | select((.time // 0) >= $started and .poured_from_bottle != true) | $name] - [("raphf@"+$v),("uploadprogress@"+$v)] == []'
PHP_DARWIN_REQUIRE_CACHE=false bash .cache-tools/scripts/tests/e2e/setup-php.test.sh
