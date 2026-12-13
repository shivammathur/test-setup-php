#!/usr/bin/env bash
set -euo pipefail
source .cache-tools/scripts/lib/lib.sh
source .cache-tools/scripts/installer/download.sh
version=$PHP_VERSION
arch=$(uname -m)
asset=$(php_darwin_asset "$version" release nts "$arch")
manifest="$RUNNER_TEMP/verified/manifest.json"
manifest_archive_bytes=$(jq -er --arg name "$asset" '.assets[]|select(.name==$name)|.bytes' "$manifest")
php_darwin_select_prefix "$manifest" "$(brew --prefix)"
expected=full
if [ -n "$range_bytes" ]; then
  expected="0-$((range_bytes - 1))"
  printf 'Reusing %s\n' "$range_kegs"
fi
# The action can reuse an already active PHP without invoking the installer.
# Exercise its underlying archive fast path explicitly on this populated host.
command bash "$RUNNER_TEMP/verified/install.sh" "$version" release nts "" "$CACHE_EXTENSIONS"
test "$(awk '$1=="reinstall" {print $2}' "$RUNNER_TEMP/requests.tsv")" = "$expected"
