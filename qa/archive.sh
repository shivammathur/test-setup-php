#!/usr/bin/env bash
set -euo pipefail
. /etc/os-release
arch=$(dpkg --print-architecture)
web="$RUNNER_TEMP/qa-web"
archive="$web/sury"
dist="$archive/dists/$VERSION_CODENAME"
mkdir -p "$archive/pool" "$dist"/{main,main/debug}/binary-$arch "$web/keys/sury"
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
(cd "$archive" && apt-ftparchive packages pool) > "$dist/main/binary-$arch/Packages"
cp "$dist/main/binary-$arch/Packages" "$dist/main/debug/binary-$arch/Packages"
for comp in main main/debug; do gzip -ck "$dist/$comp/binary-$arch/Packages" > "$dist/$comp/binary-$arch/Packages.gz"; done
for comp in main main/debug; do
  mkdir -p "$dist/$comp/source"
  printf 'Package: qa-php-archive\nBinary: qa-php-archive\nVersion: 1.0\nMaintainer: QA <apt@example.invalid>\nArchitecture: any\nFormat: 3.0 (native)\nDirectory: pool\nFiles:\n d41d8cd98f00b204e9800998ecf8427e 0 qa-php-archive_1.0.dsc\n\n' > "$dist/$comp/source/Sources"
  gzip -c "$dist/$comp/source/Sources" > "$dist/$comp/source/Sources.gz"
done
apt-ftparchive -o "APT::FTPArchive::Release::Codename=$VERSION_CODENAME" -o "APT::FTPArchive::Release::Suite=$VERSION_CODENAME" -o "APT::FTPArchive::Release::Architectures=$arch" -o 'APT::FTPArchive::Release::Components=main main/debug' release "$dist" > "$build/Release"
cp "$build/Release" "$dist/Release"
gpg --batch --yes --clearsign -o "$dist/InRelease" "$dist/Release"
gpg --batch --yes -ab -o "$dist/Release.gpg" "$dist/Release"

bash "$(dirname "${BASH_SOURCE[0]}")/hash-indexes.sh" "$dist/main/binary-$arch" "$dist/main/debug/binary-$arch"
bash "$(dirname "${BASH_SOURCE[0]}")/hash-indexes.sh" "$dist/main/source" "$dist/main/debug/source"
