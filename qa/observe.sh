#!/usr/bin/env bash
set -Ee -o pipefail
trap 'echo "::error::Selection test failed on line $LINENO during ${state:-init}/${route:-init}"' ERR
. /etc/os-release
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
  packages="$dist/main/binary-amd64"
  mkdir -p "$packages" "$archive/pool" "$root/package/DEBIAN"
  if [[ "$host" = primary/php ]]; then ver=1; else ver=2; fi
  printf 'Package: sury-qa\nVersion: %s\nArchitecture: amd64\nMaintainer: QA <qa@example.invalid>\nDescription: Repository selection fixture\n' "$ver" > "$root/package/DEBIAN/control"
  dpkg-deb --root-owner-group --build "$root/package" "$archive/pool/sury-qa_${ver}_amd64.deb"
  (cd "$archive" && apt-ftparchive packages pool > "$packages/Packages")
  gzip -c "$packages/Packages" > "$packages/Packages.gz"
  apt-ftparchive -o "APT::FTPArchive::Release::Codename=$VERSION_CODENAME" -o "APT::FTPArchive::Release::Suite=$VERSION_CODENAME" -o APT::FTPArchive::Release::Architectures=amd64 -o APT::FTPArchive::Release::Components=main release "$dist" > "$root/Release"
  gpg --batch --yes --clearsign -o "$dist/InRelease" "$root/Release"
done
echo 'Acquire::Retries "0";' | sudo tee /etc/apt/apt.conf.d/98sury-qa >/dev/null
python3 qa/serve.py >"$root/server.log" 2>&1 &
server=$!
trap 'kill "$server" 2>/dev/null || true' EXIT
echo healthy > "$root/route"
for attempt in {1..10}; do if curl -fsS "$sury/php/dists/$VERSION_CODENAME/InRelease" >/dev/null; then break; fi; sleep 1; done
if [[ "$VERSION_ID" != 22.04 ]]; then touch "$list_dir/ubuntu.sources"; fi
format=$(get_sources_format)
managed="$list_dir/setup-php-ubuntu-sury-$VERSION_CODENAME.$(get_sources_extension "$format")"
key="$key_dir/debsuryorg-archive-keyring.gpg"
runner=github
out="$GITHUB_WORKSPACE/evidence"
mkdir -p "$out"
exec > >(tee "$out/observations") 2>&1
echo '=== Existing managed Sury source with default update setting ==='
add_ppa
(
  unset update UPDATE
  read_env
  printf 'observation sury_only_update=%s\n' "$update"
)
echo '=== Restored direct Launchpad file on a warm cache ==='
write_list "$format" restored/php "$lpc_ppa/ondrej/php/ubuntu" "$VERSION_CODENAME" main "$key"
: > "$root/requests"
add_ppa
exists=no
if grep -rlF "$lpc_ppa/ondrej/php/ubuntu" "$list_dir"; then exists=yes; fi
printf 'observation warm_launchpad_remains=%s http_requests=%s\n' "$exists" "$(wc -l < "$root/requests")"
echo '=== Independent archive refresh markers ==='
update_ppa ondrej/php
: > "$root/requests"
update_ppa ondrej/php
printf 'observation php_repeat_before_apache=%s\n' "$(wc -l < "$root/requests")"
ln -s php "$ARCHIVE_ROOT/primary/apache2"
add_ppa ondrej/apache2
: > "$root/requests"
update_ppa ondrej/php
printf 'observation php_repeat_after_apache=%s\n' "$(wc -l < "$root/requests")"
echo '=== Multi-component signed repository ==='
mirror_dist="$ARCHIVE_ROOT/mirror/sury/dists/$VERSION_CODENAME"
cp -R "$mirror_dist/main" "$mirror_dist/extras"
rm "$mirror_dist/InRelease"
apt-ftparchive -o "APT::FTPArchive::Release::Codename=$VERSION_CODENAME" -o "APT::FTPArchive::Release::Suite=$VERSION_CODENAME" -o APT::FTPArchive::Release::Architectures=amd64 -o 'APT::FTPArchive::Release::Components=main extras' release "$mirror_dist" > "$root/Release"
gpg --batch --yes --clearsign -o "$mirror_dist/InRelease" "$root/Release"
add_list_with_fallback qa/components "$sury/php/" "$ppa_sp/sury/" "$key" "$VERSION_CODENAME" "main extras"
selected="$list_dir/qa-ubuntu-components-$VERSION_CODENAME.$(get_sources_extension "$format")"
printf 'observation multi_component_selected=%s\n' "$(grep '^URIs:' "$selected")"
write_list "$format" qa/control "$ppa_sp/sury/" "$VERSION_CODENAME" "main extras" "$key"
control="$list_dir/qa-ubuntu-control-$VERSION_CODENAME.$(get_sources_extension "$format")"
update_lists_helper "$control" -o APT::Update::Error-Mode=any
extras=$(apt-get -o "Dir::Etc::sourcelist=$control" -o Dir::Etc::sourceparts=- indextargets --format '$(FILENAME)' 'Identifier: Packages' 'Component: extras')
test -s "$extras"
echo 'observation mirror_extras_index_present=yes'
echo '=== Valid cached key that predates the signing key ==='
mkdir -p "$ARCHIVE_ROOT/mirror/keys/sury"
cp "$key" "$ARCHIVE_ROOT/primary/php/apt.gpg"
cp "$key" "$ARCHIVE_ROOT/mirror/keys/sury/php.gpg"
gpg --batch --yes --dearmor --output "$key" qa/launchpad-php.asc
is_gpg_keyring "$key"
rm -f "$RUNNER_TEMP/os_lists_${managed##*/}"
: > "$root/requests"
rc=0
add_ppa > "$out/old-key.log" 2>&1 || rc=$?
n=$(grep -Ec '/(apt\.gpg|keys/sury/)' "$root/requests" || true)
printf 'observation valid_stale_key_add_rc=%s key_requests=%s\n' "$rc" "$n"
cp "$root/requests" "$out/stale-key-requests.txt"
rm "$key"
add_ppa
echo 'observation refreshed_key_works=yes'
