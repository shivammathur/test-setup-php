#!/usr/bin/env bash
set -eo pipefail
. /etc/os-release
arch=$(dpkg --print-architecture)
. "$GITHUB_WORKSPACE/action/src/scripts/tools/ppa.sh"
work=$(mktemp -d /tmp/apt-fallback-XXXXXXXX)
chmod 755 "$work"
out="$GITHUB_WORKSPACE/generic-evidence"
mkdir -p "$out" "$work"/{sources,web,downloads,build/DEBIAN,temp}
sources_format=$(get_sources_format)
list_dir="$work/sources"
export GNUPGHOME="$work/gpg" RUNNER_TEMP="$work/temp"
install -d -m 700 "$GNUPGHOME"
gpg --batch --passphrase '' --quick-generate-key 'Archive test <qa@example.invalid>' rsa2048 sign 1d
signing_key="$work/vendor-archive.gpg"
gpg --export > "$signing_key"
for endpoint in upstream backup different-component; do
  section=extras
  case "$endpoint" in upstream) ver=1 ;; backup) ver=2 ;; different-component) ver=3; section=other ;; esac
  archive="$work/web/$endpoint"
  suite_dir="$archive/dists/stable"
  packages="$suite_dir/$section/binary-$arch/Packages"
  mkdir -p "$archive/pool" "${packages%/*}"
  cat > "$work/build/DEBIAN/control" <<CONTROL
Package: vendor-tool
Version: $ver
Architecture: $arch
Maintainer: QA <qa@example.invalid>
Description: Signed archive selection test
CONTROL
  dpkg-deb --root-owner-group --build "$work/build" "$archive/pool/vendor-tool_${ver}_$arch.deb"
  (cd "$archive" && apt-ftparchive packages pool > "$packages")
  gzip -c "$packages" > "$packages.gz"
  apt-ftparchive -o APT::FTPArchive::Release::Suite=stable -o APT::FTPArchive::Release::Codename=stable \
    -o APT::FTPArchive::Release::Architectures=$arch -o "APT::FTPArchive::Release::Components=$section" release "$suite_dir" > "$work/Release"
  gpg --batch --yes --clearsign -o "$suite_dir/InRelease" "$work/Release"
done
base=http://127.0.0.1:18671
python3 -u -m http.server 18671 --bind 127.0.0.1 --directory "$work/web" > "$out/http.log" 2>&1 &
server_pid=$!
trap 'kill "$server_pid" 2>/dev/null || true' EXIT
curl -fsS --retry 4 --retry-connrefused "$base/" -o /dev/null
printf 'Acquire::Retries "0";\n' | sudo tee /etc/apt/apt.conf.d/99-vendor-qa > /dev/null
ext=$(get_sources_extension "$sources_format")
active="$list_dir/vendor-$ID-tools-stable.$ext"
unchanged="$list_dir/parallel-$ID-tools-stable.$ext"
registered=(vendor/tools "$base/upstream" "$base/backup" "$signing_key" stable extras "$base/former.[v1]")
write_list "$sources_format" legacy/source "$base/former.[v1]" stable extras "$signing_key"
write_list "$sources_format" parallel/tools "$base/upstream" stable extras "$signing_key"
write_list "$sources_format" vendor/neighbor "$base/former.[v1]-tools" stable extras "$signing_key"
sha256sum "$unchanged" "$list_dir/vendor-$ID-neighbor-stable.$ext" > "$out/unrelated.sha256"
package_from() {
  local expected=$1 version=$2
  grep -Fq "$expected" "$active"
  (cd "$work/downloads" && rm -f vendor-tool_*.deb &&
    apt-get -o "Dir::Etc::sourcelist=$active" -o Dir::Etc::sourceparts=- -o Dir::State::status=/dev/null download vendor-tool &&
    [[ $(dpkg-deb -f vendor-tool_*.deb Version) == "$version" ]])
}
count_requests() { wc -l < "$out/http.log"; }
add_list_with_fallback "${registered[@]}"
package_from "$base/upstream" 1
test ! -e "$list_dir/legacy-$ID-source-stable.$ext"
if grep -F 'GET /backup/' "$out/http.log"; then exit 1; fi
stamp="$RUNNER_TEMP/os_lists_${active##*/}"
sudo touch -r "$stamp" "$active"
requests=$(count_requests)
add_list_with_fallback "${registered[@]}"
[[ $(count_requests) == "$requests" ]]
# Changing the source at the same timestamp must invalidate its selection.
write_list "$sources_format" vendor/tools "$base/backup" stable extras "$signing_key"
sudo touch -r "$stamp" "$active"
add_list_with_fallback "${registered[@]}"
package_from "$base/upstream" 1
# The new primary is correctly signed but has no Packages index for extras.
registered[1]="$base/different-component"
add_list_with_fallback "${registered[@]}"
package_from "$base/backup" 2
grep -Fq 'GET /different-component/dists/stable/InRelease' "$out/http.log"
requests=$(count_requests)
add_list_with_fallback "${registered[@]}"
[[ $(count_requests) == "$requests" ]]
cp "$active" "$out/selected-source"
write_list "$sources_format" legacy/source "$base/former.[v1]" stable extras "$signing_key"
if add_list_with_fallback vendor/tools "$base/absent-primary" "$base/absent-mirror" "$signing_key" stable extras "$base/former.[v1]"; then exit 1; fi
cmp "$active" "$out/selected-source"
test -e "$list_dir/legacy-$ID-source-stable.$ext"
sha256sum -c "$out/unrelated.sha256"
package_from "$base/backup" 2
# A working primary must win again after the selected index is removed.
index=$(apt-get -o "Dir::Etc::sourcelist=$active" -o Dir::Etc::sourceparts=- indextargets --format '$(FILENAME)' 'Identifier: Packages')
sudo rm -f "$index"
mv "$work/web/different-component" "$work/other-archive"
cp -R "$work/web/upstream" "$work/web/different-component"
suite_dir="$work/web/different-component/dists/stable"
rm "$suite_dir/InRelease"
sleep 1
apt-ftparchive -o APT::FTPArchive::Release::Suite=stable -o APT::FTPArchive::Release::Codename=stable \
  -o APT::FTPArchive::Release::Architectures=$arch -o APT::FTPArchive::Release::Components=extras release "$suite_dir" > "$work/Release"
gpg --batch --yes --clearsign -o "$suite_dir/InRelease" "$work/Release"
add_list_with_fallback "${registered[@]}"
package_from "$base/different-component" 1
echo 'Verified primary, repeat, missing component, mirror, double outage and missing cached Packages index.' | tee "$out/result"
