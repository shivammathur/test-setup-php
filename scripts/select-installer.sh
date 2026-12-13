#!/usr/bin/env bash
set -euo pipefail
cd .cache-tools
directory="$RUNNER_TEMP/verified"
mkdir -p "$directory"
if [ -n "${STAGED_RECEIPT:-}" ]; then
  "$PHP_DARWIN_NODE" scripts/release/repackage-release.cjs receipt "$PHP_VERSION" "$STAGED_RECEIPT" "$STAGED_SHA" "$directory"
  receipt="$directory/$STAGED_RECEIPT"
  jq -e --arg ref "$(git rev-parse HEAD)" '
    .commit == $ref and (.proofs|length)==8 and all(.proofs[]; .php_rebuilt==false and .platform=="Linux")
  ' "$receipt"
  PHP_DARWIN_RELEASE_MANIFEST="$directory/manifest.json" bash scripts/installer/generate-install.sh "$directory/install.sh"
  test "$(/usr/bin/openssl dgst -sha256 "$directory/install.sh" | awk '{print $NF}')" = "$(jq -r .installer_sha256 "$receipt")"
  echo "PHP_DARWIN_TEST_INSTALLER=$directory/install.sh" >> "$GITHUB_ENV"
else
  curl -fsSL --retry 2 --max-time 60 "https://github.com/shivammathur/php-darwin/releases/download/php-$PHP_VERSION/php-$PHP_VERSION-manifest.json" -o "$directory/manifest.json"
  PHP_DARWIN_RELEASE_MANIFEST="$directory/manifest.json" bash scripts/installer/generate-install.sh "$directory/install.sh"
fi
jq -e '(.assets|length)==8 and all(.assets[]; (.prefixes|length)>0)' "$directory/manifest.json"
