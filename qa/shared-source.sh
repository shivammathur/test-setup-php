#!/usr/bin/env bash
# APT supports multiple repositories in one .list or .sources file.
# A PHP migration must leave the independently administered repository usable.
set -eo pipefail
. /etc/os-release
. "$GITHUB_WORKSPACE/action/src/scripts/unix.sh"
. "$GITHUB_WORKSPACE/action/src/scripts/tools/ppa.sh"
format=$1
layout=$2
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
case "$layout" in
  custom|symlink|multi-*) shared="$list_dir/team-repositories.$ext" ;;
  alias|alias-symlink) shared="$list_dir/ondrej-php.$ext" ;;
  managed|managed-symlink|managed-vendor)
    if [[ "$ID" == ubuntu ]]; then repo=setup-php-ubuntu-sury; else repo=ondrej-debian-php; fi
    shared="$list_dir/$repo-$VERSION_CODENAME.$ext" ;;
esac
old="$ppa_sp/ondrej/php/ubuntu"
vendor="$base/vendor"
if [[ "$layout" == multi-* ]]; then
  mkdir -p "$web/launchpadcontent.net/git-core/ppa"
  ln -s "$web/sury" "$web/launchpadcontent.net/git-core/ppa/ubuntu"
  vendor="$lpc_ppa/git-core/ppa/ubuntu"
  if [[ "$ID" == ubuntu ]]; then old="$lpc_ppa/ondrej/php/ubuntu"; fi
fi
write_list "$format" seed/php "$old" "$VERSION_CODENAME" main "$key"
write_list "$format" seed/vendor "$vendor" "$VERSION_CODENAME" main "$key"
{ cat "$list_dir/seed-$ID-php-$VERSION_CODENAME.$ext"; echo; cat "$list_dir/seed-$ID-vendor-$VERSION_CODENAME.$ext"; } > "$shared"
cp "$list_dir/seed-$ID-vendor-$VERSION_CODENAME.$ext" "$work/expected-vendor"
if [[ "$layout" == multi-* ]]; then
  awk -v layout="$layout" -v old="$old" -v vendor="$vendor" '
    /^URIs:/ {
      if (layout == "multi-first") print "URIs:", old, vendor
      if (layout == "multi-last") print "URIs:", vendor, old
      if (layout == "multi-folded") printf "URIs: %s\n# Keep this comment\n %s\n", old, vendor
      next
    } { print }
  ' "$work/expected-vendor" > "$shared"
fi
if [[ "$layout" == managed-vendor ]]; then cp "$work/expected-vendor" "$shared"; fi
sudo rm -f "$list_dir"/seed-*
if [[ "$layout" == *symlink ]]; then
  mv "$shared" "$work/vendor-config"
  ln -s ../vendor-config "$shared"
fi
evidence="$GITHUB_WORKSPACE/results/$layout-$format"
mkdir -p "$evidence"
cp "$shared" "$evidence/before"
sudo apt-get -o "Dir::Etc::sourcelist=$shared" -o Dir::Etc::sourceparts=- -o APT::Get::List-Cleanup=0 -o APT::Update::Error-Mode=any update
probe=(-o "Dir::Etc::sourcelist=$shared" -o Dir::Etc::sourceparts=-)
apt-get "${probe[@]}" indextargets --format '$(REPO_URI)' 'Identifier: Packages' > "$evidence/before-indexes"
grep -Fx "$vendor/" "$evidence/before-indexes"
[[ "$layout" == managed-vendor ]] || grep -Fx "$old/" "$evidence/before-indexes"
# The main self-hosted downloader registers its own EXIT trap. Keep the
# fixture server lifecycle in the parent while the action changes APT files.
(add_ppa ondrej/php)
cp -RL "$list_dir" "$evidence/after"
shopt -s nullglob
files=("$list_dir"/*.list "$list_dir"/*.sources)
(( ${#files[@]} )) || { echo 'Migration removed all sources'; exit 20; }
# Inspect the same active files APT can open, including symlinked files.
vendor_source=$(grep -Fl -- "$vendor" "${files[@]}") || { echo 'Migration removed the vendor repository'; exit 20; }
if [[ "$REVISION" == develop ]] && grep -Fl -- "$old" "${files[@]}"; then
  echo 'The retired PHP mirror is still configured'
  exit 21
fi
apt-get -o "Dir::Etc::sourcelist=$vendor_source" -o Dir::Etc::sourceparts=- indextargets --format '$(REPO_URI)' 'Identifier: Packages' | grep -Fx "$vendor/"

# Resolve and download the package using only the surviving shared source.
if [[ "$REVISION" == develop ]]; then
  [[ "$vendor_source" != *$'\n'* ]]
  if [[ "$layout" == multi-* ]]; then
    diff -u <(grep -Ev '^(URIs:|[[:blank:]#]|$)' "$work/expected-vendor") <(grep -Ev '^(URIs:|[[:blank:]#]|$)' "$vendor_source")
    [[ "$layout" != multi-folded ]] || grep -Fx '# Keep this comment' "$vendor_source"
    actual=$(apt-get -o "Dir::Etc::sourcelist=$vendor_source" -o Dir::Etc::sourceparts=- indextargets --format '$(REPO_URI)' 'Identifier: Packages' | sort -u)
    [[ "$actual" == "$vendor/" ]]
  else
    sed '/^[[:space:]]*$/d' "$vendor_source" | cmp "$work/expected-vendor" -
  fi
  if [[ "$layout" == *symlink ]]; then
    [[ -L "$vendor_source" && "$vendor_source" -ef "$work/vendor-config" ]]
    readlink "$vendor_source" > "$evidence/vendor-link"
    [[ "$layout" == managed-symlink || "$vendor_source" == "$shared" ]]
  fi
  selected=$(grep -Fl -- "$sury/php/" "${files[@]}")
  [[ "$selected" != *$'\n'* && "$selected" != "$vendor_source" ]]
  sha256sum "${files[@]}" > "$evidence/active.sha256"
  (add_ppa ondrej/php && update_ppa ondrej/php)
  sha256sum -c "$evidence/active.sha256"
  after=("$list_dir"/*.list "$list_dir"/*.sources)
  [[ ${#files[@]} == ${#after[@]} ]]
  opts=(-o "Dir::Etc::sourcelist=$vendor_source" -o Dir::Etc::sourceparts=- -o Dir::State::status=/dev/null)
  sudo apt-get "${opts[@]}" -o APT::Update::Error-Mode=any update
  cd "$work"
  apt-get "${opts[@]}" --print-uris download qa-php-archive | tee "$evidence/vendor-uri"
  grep -Fq "$vendor/pool/" "$evidence/vendor-uri"
  apt-get "${opts[@]}" download qa-php-archive
  dpkg-deb -f qa-php-archive*.deb Package Version Architecture > "$evidence/vendor-package"
fi
