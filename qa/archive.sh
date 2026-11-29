#!/usr/bin/env bash
set -euo pipefail
. /etc/os-release
web="$RUNNER_TEMP/qa-web"
archive="$web/sury"
dist="$archive/dists/$VERSION_CODENAME"
mkdir -p "$archive/pool" "$dist"/{main,main/debug}/binary-amd64 "$web/keys/sury"
build=$(mktemp -d)
export GNUPGHOME="$build/key"
install -d -m700 "$GNUPGHOME"
gpg --batch --pinentry-mode loopback --passphrase '' --quick-generate-key 'QA archive <apt@example.invalid>' rsa2048 sign 1d
gpg --export > "$web/keys/sury/php.gpg"
mkdir -p "$build/package/DEBIAN"
cat > "$build/package/DEBIAN/control" <<'CONTROL'
Package: qa-php-archive
Version: 1.0
Architecture: all
Maintainer: QA <apt@example.invalid>
Description: Signed add_list test package
CONTROL
dpkg-deb --build "$build/package" "$archive/pool/qa-php-archive.deb"
(cd "$archive" && apt-ftparchive packages pool) > "$dist/main/binary-amd64/Packages"
cp "$dist/main/binary-amd64/Packages" "$dist/main/debug/binary-amd64/Packages"
for comp in main main/debug; do gzip -ck "$dist/$comp/binary-amd64/Packages" > "$dist/$comp/binary-amd64/Packages.gz"; done
apt-ftparchive -o "APT::FTPArchive::Release::Codename=$VERSION_CODENAME" -o "APT::FTPArchive::Release::Suite=$VERSION_CODENAME" -o 'APT::FTPArchive::Release::Architectures=amd64' -o 'APT::FTPArchive::Release::Components=main main/debug' release "$dist" > "$build/Release"
cp "$build/Release" "$dist/Release"
gpg --batch --yes --clearsign -o "$dist/InRelease" "$dist/Release"
gpg --batch --yes -ab -o "$dist/Release.gpg" "$dist/Release"

bash "$(dirname "${BASH_SOURCE[0]}")/hash-indexes.sh" "$dist/main/binary-amd64" "$dist/main/debug/binary-amd64"
