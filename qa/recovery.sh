#!/usr/bin/env bash
# Variables supplied to and by the sourced setup-php implementation.
# shellcheck disable=SC2034,SC2154
set -Ee -o pipefail
trap 'echo "::error::Recovery test failed on line $LINENO during ${mode:-setup}"' ERR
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
gpg --batch --passphrase '' --quick-generate-key 'APT QA <apt@example.invalid>' rsa2048 cert 1d
signing_cert=$(gpg --batch --with-colons --list-keys | awk -F: '$1 == "fpr" && !seen++ {print $10}')
gpg --batch --passphrase '' --quick-add-key "$signing_cert" rsa2048 sign 1d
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
runner=github
out="$GITHUB_WORKSPACE/evidence"
mkdir -p "$out"
exec > >(tee "$out/observations") 2>&1
add_ppa
(
  unset update UPDATE
  read_env
  [[ "$update" == true ]]
)
for url in "$lpc_ppa/ondrej/php/ubuntu" "$lp_ppa/ondrej/php/ubuntu"; do
  write_list "$format" restored/php "$url" "$VERSION_CODENAME" main "$key"
  : > "$root/requests"
  add_ppa
  test ! -s "$root/requests"
  if grep -lrF "$url" "$list_dir"; then exit 1; fi
  test -s "$managed"
done
echo 'PASS forced Sury-only update and removal of both direct Launchpad hosts on warm cache with zero requests'
update_ppa ondrej/php
: > "$root/requests"
update_ppa ondrej/php
test ! -s "$root/requests"
ln -s php "$ARCHIVE_ROOT/primary/apache2"
add_ppa ondrej/apache2
: > "$root/requests"
update_ppa ondrej/php
test ! -s "$root/requests"
echo 'PASS adding Apache preserves the PHP refresh marker'
# A changed source must get a new refresh and a failed one must remain retryable.
sudo sed -i 's@/primary/php/@/changed/php/@g' "$managed"
: > "$root/requests"
if update_ppa ondrej/php; then exit 1; fi
grep -Fq "/changed/php/dists/$VERSION_CODENAME/InRelease" "$root/requests"
ln -s primary "$ARCHIVE_ROOT/changed"
: > "$root/requests"
update_ppa ondrej/php
grep -Fq "/changed/php/dists/$VERSION_CODENAME/InRelease" "$root/requests"
: > "$root/requests"
update_ppa ondrej/php
test ! -s "$root/requests"
echo 'PASS changed list content invalidates its refresh marker and failed updates can be retried'
sudo sed -i 's@/changed/php/@/primary/php/@g' "$managed"
managed_key="$key_dir/sury-php-keyring.gpg"
primary_key="$ARCHIVE_ROOT/primary/php/apt.gpg"
mirror_key="$ARCHIVE_ROOT/mirror/keys/sury/php.gpg"
mkdir -p "${mirror_key%/*}"
cp "$key" "$root/current.gpg"
gpg --batch --yes --dearmor --output "$root/stale.gpg" qa/launchpad-php.asc
for mode in primary mirror-stale mirror-offline neither; do
  cp "$root/stale.gpg" "$key"
  sudo install -m644 "$root/stale.gpg" "$managed_key"
  cp "$root/current.gpg" "$mirror_key"
  case "$mode" in
    primary) cp "$root/current.gpg" "$primary_key" ;;
    mirror-stale) cp "$root/stale.gpg" "$primary_key" ;;
    mirror-offline) rm -f "$primary_key" ;;
    neither) cp "$root/stale.gpg" "$primary_key"; cp "$root/stale.gpg" "$mirror_key" ;;
  esac
  rm -f "$RUNNER_TEMP/os_lists_${managed##*/}"
  : > "$root/requests"
  cp "$managed" "$root/source-before"
  rc=0
  add_ppa > "$out/$mode.log" 2>&1 || rc=$?
  grep -Eiq 'NO_PUBKEY|Missing key' "$out/$mode.log"
  grep -E '/(apt\.gpg|keys/sury/)' "$root/requests" > "$out/$mode.urls"
  if [[ "$mode" == primary ]]; then
    diff -u <(echo /primary/php/apt.gpg) "$out/$mode.urls"
  else
    diff -u <(printf '%s\n' /primary/php/apt.gpg /mirror/keys/sury/php.gpg) "$out/$mode.urls"
  fi
  cmp "$key" "$root/stale.gpg"
  if [[ "$mode" == neither ]]; then
    [[ "$rc" != 0 ]]
    cmp "$managed_key" "$root/stale.gpg"
    cmp "$managed" "$root/source-before"
  else
    [[ "$rc" == 0 ]]
    cmp "$managed_key" "$root/current.gpg"
    grep -Fq "$managed_key" "$managed"
    grep -Fq "$sury/php/" "$managed"
    (cd "$root" && apt-get -o "Dir::Etc::sourcelist=$managed" -o Dir::Etc::sourceparts=- download sury-qa && test "$(dpkg-deb -f sury-qa*.deb Version)" == 1 && rm sury-qa*.deb)
    : > "$root/requests"
    add_ppa
    test ! -s "$root/requests"
  fi
  echo "PASS signing-subkey rotation $mode"
done
