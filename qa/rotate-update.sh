#!/usr/bin/env bash
# Variables supplied to and by the sourced setup-php implementation.
# shellcheck disable=SC2034,SC2154
set -Ee -o pipefail
trap 'echo "::error::Recovery test failed on line $LINENO during ${mode:-setup}"' ERR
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
sudo find /var/lib/apt/lists -name '*127.0.0.1*' -delete
add_ppa
stamp="$RUNNER_TEMP/os_lists_${managed##*/}"
test -s "$stamp"
test ! -e "/tmp/os_lists_refresh_${managed##*/}"
rotated='Rotated archive <rotated@example.invalid>'
gpg --batch --passphrase '' --quick-generate-key "$rotated" rsa2048 sign 1d
for host in primary/php mirror/sury; do
  dist="$ARCHIVE_ROOT/$host/dists/$VERSION_CODENAME"
  rm -f "$dist/InRelease"
  apt-ftparchive -o "APT::FTPArchive::Release::Codename=$VERSION_CODENAME" -o "APT::FTPArchive::Release::Suite=$VERSION_CODENAME" -o APT::FTPArchive::Release::Architectures=amd64 -o APT::FTPArchive::Release::Components=main release "$dist" > "$root/Release"
  gpg --batch --yes --local-user "$rotated" --clearsign -o "$dist/InRelease" "$root/Release"
done
mkdir -p "$ARCHIVE_ROOT/mirror/keys/sury"
gpg --batch --export "$rotated" > "$ARCHIVE_ROOT/primary/php/apt.gpg"
cp "$ARCHIVE_ROOT/primary/php/apt.gpg" "$ARCHIVE_ROOT/mirror/keys/sury/php.gpg"
: > "$root/requests"
status=0
update_ppa ondrej/php || status=$?
printf 'explicit_status=%s\nmetadata_requests=%s\nkey_requests=%s\n' "$status" "$(grep -c '/InRelease$' "$root/requests" || true)" "$(grep -Ec '/(apt\.gpg|keys/sury/)' "$root/requests" || true)" > "$out/explicit-refresh"
: > "$root/requests"
add_ppa
printf 'warm_add_requests=%s\n' "$(wc -l < "$root/requests")" >> "$out/explicit-refresh"
# Verify the fixture can actually recover with a cold add.
rm -f "$stamp"
add_ppa
grep -Fq /primary/php/apt.gpg "$root/requests"
cat "$out/explicit-refresh"
