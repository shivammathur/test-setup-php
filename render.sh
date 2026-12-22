#!/usr/bin/env bash
set -euo pipefail
mkdir -p candidate bin builder/builds/packages
export GH_BINARY
GH_BINARY="$(command -v gh)"
export OUTPUT="$PWD/candidate" PATH="$PWD/bin:$PATH"
cat > bin/gh <<'SH'
#!/usr/bin/env bash
set -euo pipefail
case "$1 $2" in
  'release list') exec "$GH_BINARY" "$@" ;;
  'release view') exit 0 ;;
  'release download')
    if [[ $5 = build.log || $5 = *.commits ]]; then exit 1; fi
    "$GH_BINARY" "$@"
    if [[ $3 = 8.7 ]]; then cp php8.7.commits "${!#}/"; fi ;;
  'release upload')
    if [[ $4 == */install.sh ]]; then cp "$4" "$OUTPUT/install-$3.sh"; fi ;;
  *) exit 1 ;;
esac
SH
chmod +x bin/gh
cd builder
[[ $(command -v gh) == */bin/gh && $(command -v gh) != "$GH_BINARY" ]]
for test in scripts/tests/install-*.sh scripts/tests/release-version.sh; do bash "$test"; done
fetch() {
  local target=$1
  curl --retry 4 --retry-all-errors --connect-timeout 15 -fsSL "https://github.com/shivammathur/php-builder/releases/download/${target:0:3}/php_$target.tar.zst" -o "builds/packages/php_$target.tar.zst"
}
pids=()
fetch 8.4+ubuntu24.04 & pids+=("$!")
for arch in '' _arm64; do
  for variant in '' -zts -asan -zts-asan; do
    fetch "8.7$variant+ubuntu24.04$arch" & pids+=("$!")
  done
done
for pid in "${pids[@]}"; do wait "$pid"; done
bash scripts/release.sh
[[ $(wc -l < php8.7.commits) = 8 ]]
bash scripts/publish-installer.sh
cmp "$OUTPUT/install-8.4.sh" "$OUTPUT/install-8.7.sh"
cp php8.7.commits "$OUTPUT/"
cp "$OUTPUT/install-8.7.sh" "$OUTPUT/install.sh"
sed -n '/declare -A php_versions=(/,/^)/p' "$OUTPUT/install.sh"
[[ $(grep -Ec '^  \[[0-9]+\.[0-9]+\]=' "$OUTPUT/install.sh") -eq 14 ]]
bash -n "$OUTPUT/install.sh"
cd "$OUTPUT"
sha256sum install.sh > SHA256SUMS
