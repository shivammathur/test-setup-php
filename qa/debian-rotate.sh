#!/usr/bin/env bash
# Debian PHP uses a direct source and a different retry path from Ubuntu PHP.
set -Eeo pipefail
trap 'echo "Debian PHP rotation failed at $LINENO" >&2' ERR
. /etc/os-release
. "$GITHUB_WORKSPACE/action/src/scripts/unix.sh"
. "$GITHUB_WORKSPACE/action/src/scripts/tools/ppa.sh"
runner=self-hosted debug=release
work=$(mktemp -d)
chmod 755 "$work"
sources_format=$(get_sources_format)
list_dir="$work/sources" key_dir="$work/keys"
mkdir -p "$list_dir" "$key_dir" "$work/index" "$work/first" "$work/second"
export APT_CONFIG="$work/config"
printf 'Dir::State::lists "%s";\nDir::Cache::pkgcache "";\n' "$work/index" > "$APT_CONFIG"
sudo() { /usr/bin/sudo env "APT_CONFIG=$APT_CONFIG" "$@"; }
for generation in first second; do
  RUNNER_TEMP="$work/$generation" bash qa/archive.sh
  cp "$work/$generation/qa-web/keys/sury/php.gpg" "$work/$generation/qa-web/sury/apt.gpg"
done
ln -s "$work/first/qa-web" "$work/active"
ln -s sury "$work/first/qa-web/php"
ln -s sury "$work/second/qa-web/php"
python3 -m http.server 18446 --bind 127.0.0.1 --directory "$work" > "$work/http.log" 2>&1 &
pid=$!
trap 'kill "$pid" 2>/dev/null || true' EXIT
sury=http://127.0.0.1:18446/active
ppa_sp="$sury"
curl -fsS --retry 5 --retry-connrefused "$sury/php/apt.gpg" -o /dev/null
add_ppa
source_path="$list_dir/ondrej-debian-php-$VERSION_CODENAME.$(get_sources_extension "$sources_format")"
cp "$source_path" "$work/before"
original="$key_dir/ondrej-php-keyring.gpg"
cmp "$original" "$work/first/qa-web/keys/sury/php.gpg"
mv "$work/second/qa-web/sury/apt.gpg" "$work/second-key"
mv "$work/second/qa-web/keys/sury/php.gpg" "$work/mirror-key"
ln -sfn "$work/second/qa-web" "$work/active"
# Force real verification against the rotated InRelease even if both fixture
# archives were generated within one HTTP Last-Modified second.
sudo find "$work/index" -maxdepth 1 -name '*InRelease' -delete
if add_ppa; then echo 'Accepted an unavailable signer'; exit 1; fi
cmp "$work/before" "$source_path"
cmp "$original" "$work/first/qa-web/keys/sury/php.gpg"
cp "$work/second-key" "$work/second/qa-web/keys/sury/php.gpg"
add_ppa
cmp "$original" "$work/first/qa-web/keys/sury/php.gpg"
cmp "$key_dir/sury-php-keyring.gpg" "$work/second-key"
grep -Fq "$key_dir/sury-php-keyring.gpg" "$source_path"
update_ppa ondrej/php
(cd "$work" && apt-get -o "Dir::Etc::sourcelist=$source_path" -o Dir::Etc::sourceparts=- download qa-php-archive && test "$(dpkg-deb -f qa-php-archive*.deb Version)" == 1.0)
echo 'PASS Debian signer recovery from the key mirror and package download'
