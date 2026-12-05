#!/usr/bin/env bash
# APT supports multiple repositories in one .list or .sources file.
# A PHP migration must leave the independently administered repository usable.
set -eo pipefail
. /etc/os-release
. "$GITHUB_WORKSPACE/action/src/scripts/unix.sh"
. "$GITHUB_WORKSPACE/action/src/scripts/tools/ppa.sh"
format=$1
runner=$RUNNER_MODE debug=release
work=$(mktemp -d)
chmod 755 "$work"
export RUNNER_TEMP="$work" APT_CONFIG="$work/apt.conf"
mkdir "$work/index"
printf 'Dir::State::lists "%s";\nDir::Cache::pkgcache "";\nDir::Cache::srcpkgcache "";\n' "$work/index" > "$APT_CONFIG"
sudo() { /usr/bin/sudo env "APT_CONFIG=$APT_CONFIG" "$@"; }
bash qa/archive.sh
web="$work/qa-web"
key="$web/keys/sury/php.gpg"
cp "$key" "$web/sury/apt.gpg"
list_dir="$work/sources" key_dir="$work/keyrings" sources_format=$format
mkdir -p "$list_dir" "$key_dir" "$web"/{upstream,old/ondrej/php,launchpadcontent.net/ondrej/php,pks,api/~ondrej/+archive/ubuntu}
for link in vendor upstream/php old/ondrej/php/ubuntu launchpadcontent.net/ondrej/php/ubuntu; do ln -s "$web/sury" "$web/$link"; done
fp=$(gpg --batch --show-keys --with-colons "$key" | awk -F: '$1=="fpr"{print $10;exit}')
printf '{"signing_key_fingerprint":"%s"}\n' "$fp" > "$web/api/~ondrej/+archive/ubuntu/php"
cp "$key" "$web/pks/lookup"
cp "$key" "$key_dir/debsuryorg-archive-keyring.gpg"
port=18444
[[ "$format" != deb822 ]] || port=18447
base="http://127.0.0.1:$port"
sury="$base/upstream" ppa_sp="$base/old" sp="$base/alias" lpc_ppa="$base/launchpadcontent.net" lp_ppa="$base/launchpad"
lp_api=("$base/api" "$base/api")
sks=("$base")
python3 -m http.server "$port" --bind 127.0.0.1 --directory "$web" > "$work/server.log" 2>&1 &
pid=$!
trap 'kill "$pid" 2>/dev/null || true; wait "$pid" 2>/dev/null || true' EXIT
curl -fsS --retry 5 --retry-connrefused "$base/vendor/apt.gpg" -o "$work/served-key"
cmp "$key" "$work/served-key"
ext=$(get_sources_extension "$format")
shared="$list_dir/team-repositories.$ext"
write_list "$format" seed/php "$ppa_sp/ondrej/php/ubuntu" "$VERSION_CODENAME" main "$key"
write_list "$format" seed/vendor "$base/vendor" "$VERSION_CODENAME" main "$key"
{ cat "$list_dir/seed-$ID-php-$VERSION_CODENAME.$ext"; echo; cat "$list_dir/seed-$ID-vendor-$VERSION_CODENAME.$ext"; } > "$shared"
sudo rm -f "$list_dir"/seed-*
evidence="$GITHUB_WORKSPACE/results/shared-$format"
mkdir -p "$evidence"
cp "$shared" "$evidence/before"
sudo apt-get -o "Dir::Etc::sourcelist=$shared" -o Dir::Etc::sourceparts=- -o APT::Get::List-Cleanup=0 -o APT::Update::Error-Mode=any update
# The main self-hosted downloader registers its own EXIT trap. Keep the
# fixture server lifecycle in the parent while the action changes APT files.
(add_ppa ondrej/php)
cp -r "$list_dir" "$evidence/after"
if [[ "$REVISION" == develop ]] && grep -rF "$ppa_sp/ondrej/php/ubuntu" "$list_dir"; then
  echo 'The retired PHP mirror is still configured'
  exit 1
fi
vendor_source=$(grep -Flr -- "$base/vendor" "$list_dir") || { echo 'Migration removed the unrelated signed vendor repository'; exit 1; }
apt-get -o "Dir::Etc::sourcelist=$vendor_source" -o Dir::Etc::sourceparts=- indextargets --format '$(REPO_URI)' 'Identifier: Packages' | grep -Fx "$base/vendor/"

# Resolve and download the package using only the surviving shared source.
if [[ "$REVISION" == develop ]]; then
  opts=(-o "Dir::Etc::sourcelist=$vendor_source" -o Dir::Etc::sourceparts=- -o Dir::State::status=/dev/null)
  sudo apt-get "${opts[@]}" -o APT::Update::Error-Mode=any update
  cd "$work"
  apt-get "${opts[@]}" --print-uris download qa-php-archive | tee "$evidence/vendor-uri"
  grep -Fq "$base/vendor/pool/" "$evidence/vendor-uri"
  apt-get "${opts[@]}" download qa-php-archive
  dpkg-deb -f qa-php-archive*.deb Package Version Architecture > "$evidence/vendor-package"
fi
