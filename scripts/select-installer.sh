#!/usr/bin/env bash
set -euo pipefail
cd .cache-tools
directory="$RUNNER_TEMP/verified"
mkdir -p "$directory"
curl -fsSL --retry 2 --max-time 60 "https://github.com/shivammathur/php-darwin/releases/download/php-$PHP_VERSION/php-$PHP_VERSION-manifest.json" -o "$directory/manifest.json"
PHP_DARWIN_RELEASE_MANIFEST="$directory/manifest.json" bash scripts/installer/generate-install.sh "$directory/install.sh"
jq -e '(.assets|length)==8 and all(.assets[]; (.prefixes|length)>0)' "$directory/manifest.json"
