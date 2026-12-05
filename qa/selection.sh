#!/usr/bin/env bash
set -Ee -o pipefail
trap 'echo "::error::Selection test failed on line $LINENO during ${state:-init}/${route:-init}"' ERR
. /etc/os-release
arch=$(dpkg --print-architecture)
. "$GITHUB_WORKSPACE/action/src/scripts/unix.sh"
. "$GITHUB_WORKSPACE/action/src/scripts/tools/ppa.sh"
root=$(mktemp -d /tmp/sury-select-XXXXXXXX)
chmod 755 "$root"
export ARCHIVE_ROOT="$root/web" GNUPGHOME="$root/gnupg"
mkdir -m 700 "$GNUPGHOME"
mkdir -p "$ARCHIVE_ROOT"
list_dir="$root/sources"
key_dir="$root/keys"
mkdir -p "$list_dir" "$key_dir"
gpg --batch --passphrase '' --quick-generate-key 'APT QA <apt@example.invalid>' rsa2048 sign 1d
gpg --batch --export > "$key_dir/debsuryorg-archive-keyring.gpg"
sury=http://127.0.0.1:18763/primary
ppa_sp=http://127.0.0.1:18763/mirror
sp=http://127.0.0.1:18763/old-alias
debug=release
for host in primary/php mirror/sury; do
  archive="$ARCHIVE_ROOT/$host"
  dist="$archive/dists/$VERSION_CODENAME"
  packages="$dist/main/binary-$arch"
  mkdir -p "$packages" "$archive/pool" "$root/package/DEBIAN"
  if [[ "$host" = primary/php ]]; then ver=1; else ver=2; fi
  printf 'Package: sury-qa\nVersion: %s\nArchitecture: %s\nMaintainer: QA <qa@example.invalid>\nDescription: Repository selection fixture\n' "$ver" "$arch" > "$root/package/DEBIAN/control"
  dpkg-deb --root-owner-group --build "$root/package" "$archive/pool/sury-qa_${ver}_$arch.deb"
  (cd "$archive" && apt-ftparchive packages pool > "$packages/Packages")
  gzip -c "$packages/Packages" > "$packages/Packages.gz"
  apt-ftparchive -o "APT::FTPArchive::Release::Codename=$VERSION_CODENAME" -o "APT::FTPArchive::Release::Suite=$VERSION_CODENAME" -o APT::FTPArchive::Release::Architectures=$arch -o APT::FTPArchive::Release::Components=main release "$dist" > "$root/Release"
  gpg --batch --yes --clearsign -o "$dist/InRelease" "$root/Release"
done
bash qa/hash-indexes.sh "$ARCHIVE_ROOT/mirror/sury/dists/$VERSION_CODENAME/main/binary-$arch"
echo 'Acquire::Retries "0";' | sudo tee /etc/apt/apt.conf.d/98sury-qa >/dev/null
python3 qa/serve.py >"$root/server.log" 2>&1 &
server=$!
trap 'kill "$server" 2>/dev/null || true' EXIT
echo healthy > "$root/route"
for attempt in {1..10}; do if curl -fsS "$sury/php/dists/$VERSION_CODENAME/InRelease" >/dev/null; then break; fi; sleep 1; done
if [[ -e "/etc/apt/sources.list.d/$ID.sources" ]]; then touch "$list_dir/$ID.sources"; fi
format=$(get_sources_format)
managed="$list_dir/setup-php-ubuntu-sury-$VERSION_CODENAME.$(get_sources_extension "$format")"
key="$key_dir/debsuryorg-archive-keyring.gpg"
for state in none launchpad launchpad-mirror sury sury-mirror two-host-list; do
  for route in healthy bad-index offline; do
    sudo rm -f "$list_dir"/{seed-ubuntu-php*,setup-php-ubuntu-sury*}
    sudo find /var/lib/apt/lists -name '*127.0.0.1*' -delete
    case $state in
      none) seed= ;;
      launchpad) seed="$lpc_ppa/ondrej/php/ubuntu" ;;
      launchpad-mirror) seed="$ppa_sp/ondrej/php/ubuntu" ;;
      sury) seed="$sury/php/" ;;
      sury-mirror) seed="$ppa_sp/sury/" ;;
      two-host-list) seed=mirror+file:/etc/apt/setup-php-sury-mirrors.txt ;;
    esac
    if [[ -n "$seed" ]]; then write_list "$format" seed/php "$seed" "$VERSION_CODENAME" main "$key"; fi
    echo "$route" > "$root/route"
    : > "$root/requests"
    add_ppa
    if [[ "$route" = healthy ]]; then expected="$sury/php/"; ver=1; else expected="$ppa_sp/sury/"; ver=2; fi
    grep -Fq "$expected" "$managed"
    [[ ! -e "$list_dir/seed-ubuntu-php-$VERSION_CODENAME.$(get_sources_extension "$format")" ]]
    grep -Fxq "/primary/php/dists/$VERSION_CODENAME/InRelease" "$root/requests"
    opts=(-o "Dir::Etc::sourcelist=$managed" -o Dir::Etc::sourceparts=- -o Dir::State::status=/dev/null -o Dir::Cache::pkgcache= -o Dir::Cache::srcpkgcache=)
    (cd "$root" && apt-get "${opts[@]}" download sury-qa)
    test "$(dpkg-deb -f "$root"/sury-qa*.deb Version)" = "$ver"
    rm "$root"/sury-qa*.deb
    if [[ "$route" = healthy ]]; then
      if grep -q '^/mirror/' "$root/requests"; then cat "$root/requests"; exit 1; fi
    else
      grep -Fxq "/mirror/sury/dists/$VERSION_CODENAME/InRelease" "$root/requests"
      grep -q "^/mirror/sury/dists/.*/binary-$arch/by-hash/SHA" "$root/requests"
      if grep -q '^/primary/php/pool/' "$root/requests"; then exit 1; fi
    fi
    : > "$root/requests"
    write_list "$format" restored/php "$sp/ondrej/php/ubuntu" "$VERSION_CODENAME" main "$key"
    add_ppa
    test ! -s "$root/requests"
    [[ ! -f "$list_dir/restored-ubuntu-php-$VERSION_CODENAME.$(get_sources_extension "$format")" ]]
    update_ppa ondrej/php
    if [[ "$route" = healthy ]]; then selected=/primary/php; else selected=/mirror/sury; fi
    grep -Fxq "$selected/dists/$VERSION_CODENAME/InRelease" "$root/requests"
    if grep -Fv "$selected/" "$root/requests"; then exit 1; fi
    : > "$root/requests"
    update_ppa ondrej/php "$expected"
    test ! -s "$root/requests"
    if update_ppa qa/missing "$sury/missing/"; then exit 1; fi
    test ! -s "$root/requests"
    printf '%s %s -> %s\n' "$state" "$route" "$expected" | tee -a "$GITHUB_STEP_SUMMARY"
  done
done
cp "$managed" "$root/previous"
sudo find /var/lib/apt/lists -name '*127.0.0.1*' -delete
echo both-bad > "$root/route"
if add_ppa; then exit 1; fi
cmp "$root/previous" "$managed"
echo healthy > "$root/route"
add_ppa
grep -Fq "$sury/php/" "$managed"

# A later job must reconsider a mirror selection after the primary recovers.
sudo find /var/lib/apt/lists -name '*127.0.0.1*' -delete
echo offline > "$root/route"
add_ppa
grep -Fq "$ppa_sp/sury/" "$managed"
touch -d '8 days ago' "${RUNNER_TEMP:-/tmp}/os_lists_${managed##*/}"
echo healthy > "$root/route"
add_ppa
grep -Fq "$sury/php/" "$managed"

# A cached index from the previous call must not hide a damaged keyring.
runner=github
good="$root/public.gpg"
cp "$key" "$good"
primary_key="$ARCHIVE_ROOT/primary/php/apt.gpg"
mirror_key="$ARCHIVE_ROOT/mirror/keys/sury/php.gpg"
managed_key="$key_dir/sury-php-keyring.gpg"
mkdir -p "$(dirname "$mirror_key")"
gpg --batch --armor --export > "$mirror_key"
for kind in html empty truncated; do
  case "$kind" in
    html) echo '<html>Temporarily unavailable</html>' > "$primary_key" ;;
    empty) : > "$primary_key" ;;
    truncated) head -c 12 "$good" > "$primary_key" ;;
  esac
  cp "$primary_key" "$key"
  sudo cp "$primary_key" "$managed_key"
  : > "$root/requests"
  add_ppa
  diff -u <(printf '%s\n' /primary/php/apt.gpg /mirror/keys/sury/php.gpg) <(head -n 2 "$root/requests")
  grep -Fxq "/primary/php/dists/$VERSION_CODENAME/InRelease" "$root/requests"
  if grep -q '^/mirror/sury/' "$root/requests"; then exit 1; fi
  cmp "$managed_key" "$good"
  echo "HTTP 200 $kind rejected, armored mirror key installed, primary archive verified."
done

# Neither bad endpoint may replace a working keyring or install an invalid one.
head -c 12 "$good" > "$mirror_key"
: > "$root/requests"
if add_key sury/php "$sury/php/" "$VERSION_CODENAME" "$sury/php/apt.gpg" "$managed_key" "$ppa_sp/keys/sury/php.gpg"; then exit 1; fi
cmp "$managed_key" "$good"
diff -u <(printf '%s\n' /primary/php/apt.gpg /mirror/keys/sury/php.gpg) "$root/requests"
sudo rm "$managed_key"
cp "$managed" "$root/previous"
: > "$root/requests"
if add_ppa; then exit 1; fi
test ! -e "$managed_key"
cmp "$managed" "$root/previous"
diff -u <(printf '%s\n' /primary/php/apt.gpg /mirror/keys/sury/php.gpg) "$root/requests"
echo 'Two HTTP 200 invalid keys stopped setup before APT and preserved the existing source.'

[[ ! -s "$root/retired-requests" ]]
echo "Zero HTTP requests to retired mirror paths across all archive states."
