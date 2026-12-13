#!/usr/bin/env bash
set -euo pipefail
cd .cache-tools
directory="$RUNNER_TEMP/verified"
mkdir -p "$directory"
if [ "${ARCHIVE:-}" = published ]; then
  for name in install.sh "php-$PHP_VERSION-manifest.json"; do
    curl -fsSL --retry 2 --max-time 60 "https://github.com/shivammathur/php-darwin/releases/download/php-$PHP_VERSION/$name" -o "$directory/$name"
  done
  mv "$directory/php-$PHP_VERSION-manifest.json" "$directory/manifest.json"
  test "$(shasum -a 256 "$directory/install.sh" | awk '{print $1}')" = "31e74158a51b89ff0a2c79c629d3a4711093e62a7448bda97658195c2fc53916"
  test "$(shasum -a 256 "$directory/manifest.json" | awk '{print $1}')" = "662c7e43e63c434f6e41bece3a7bda416276bc5dd2d0e05456f450b9ab2a7374"
  exit 0
elif [ -n "${STAGED_RECEIPT:-}" ]; then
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
