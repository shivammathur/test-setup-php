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
tested_name=$QA_ARCHIVE
tested_ppa=ondrej/$tested_name
mirror_path=sury
[[ "$tested_name" != apache2 ]] || mirror_path=apache2
primary_path="primary/$tested_name"
fallback_path="mirror/$mirror_path"
for host in "$primary_path" "$fallback_path"; do
  archive="$ARCHIVE_ROOT/$host"
  dist="$archive/dists/$VERSION_CODENAME"
  packages="$dist/main/binary-$arch"
  mkdir -p "$packages" "$archive/pool" "$root/package/DEBIAN"
  if [[ "$host" = "$primary_path" ]]; then ver=1; else ver=2; fi
  printf 'Package: sury-qa\nVersion: %s\nArchitecture: %s\nMaintainer: QA <qa@example.invalid>\nDescription: Repository selection fixture\n' "$ver" "$arch" > "$root/package/DEBIAN/control"
  dpkg-deb --root-owner-group --build "$root/package" "$archive/pool/sury-qa_${ver}_$arch.deb"
  (cd "$archive" && apt-ftparchive packages pool > "$packages/Packages")
  gzip -c "$packages/Packages" > "$packages/Packages.gz"
  apt-ftparchive -o "APT::FTPArchive::Release::Codename=$VERSION_CODENAME" -o "APT::FTPArchive::Release::Suite=$VERSION_CODENAME" -o APT::FTPArchive::Release::Architectures=$arch -o APT::FTPArchive::Release::Components=main release "$dist" > "$root/Release"
  gpg --batch --yes --clearsign -o "$dist/InRelease" "$root/Release"
done
bash qa/hash-indexes.sh "$ARCHIVE_ROOT/$fallback_path/dists/$VERSION_CODENAME/main/binary-$arch"
echo 'Acquire::Retries "0";' | sudo tee /etc/apt/apt.conf.d/98sury-qa >/dev/null
python3 qa/serve.py >"$root/server.log" 2>&1 &
server=$!
trap 'kill "$server" 2>/dev/null || true' EXIT
echo healthy > "$root/route"
for attempt in {1..10}; do if curl -fsS "$sury/$tested_name/dists/$VERSION_CODENAME/InRelease" >/dev/null; then break; fi; sleep 1; done
if [[ -e "/etc/apt/sources.list.d/$ID.sources" ]]; then touch "$list_dir/$ID.sources"; fi
format=$(get_sources_format)
repo=${ppa_sources[$ID/$tested_ppa]}
managed="$list_dir/${repo%%/*}-$ID-${repo#*/}-$VERSION_CODENAME.$(get_sources_extension "$format")"
packaged_key="$key_dir/debsuryorg-archive-keyring.gpg"
managed_key="$key_dir/sury-$tested_name-keyring.gpg"
primary_key="$ARCHIVE_ROOT/$primary_path/apt.gpg"
fallback_key="$ARCHIVE_ROOT/mirror/keys/sury/$tested_name.gpg"
mkdir -p "${fallback_key%/*}"
runner=github
out="$GITHUB_WORKSPACE/evidence/$tested_name-$QA_ROUTE"
mkdir -p "$out"
trace_dir=/var/tmp/ppa-benchmark
sudo install -d -m 755 "$trace_dir"
for log in calls apt.log; do sudo install -o "$(id -un)" -m 644 /dev/null "$trace_dir/$log"; done
sudo install -m 755 bench/apt-get /usr/local/sbin/apt-get
test "$(sudo sh -c 'command -v apt-get')" = /usr/local/sbin/apt-get
sudo find /var/lib/apt/lists -name '*127.0.0.1*' -delete
stamp="$RUNNER_TEMP/os_lists_${managed##*/}"
marker="/tmp/os_lists_refresh_${managed##*/}"
rm -f "$stamp" "$marker"
chosen=$primary_path
version=1
if [[ "$QA_ROUTE" == mirror ]]; then
  echo mirror-skew > "$root/route"
  chosen=$fallback_path
  version=2
fi
expected_uri="http://127.0.0.1:18763/$chosen/"
cp "$packaged_key" "$root/initial-key.gpg"
if [[ "$QA_ROUTE" == mirror ]]; then
  # Confirm the mutable index is skewed before recording APT's requests.
  curl -fsS "${expected_uri}dists/$VERSION_CODENAME/main/binary-$arch/Packages.gz" > "$root/mutable"
  if cmp -s "$root/mutable" "$ARCHIVE_ROOT/$fallback_path/dists/$VERSION_CODENAME/main/binary-$arch/Packages.gz"; then exit 1; fi
fi
: > "$root/requests"
add_ppa "$tested_ppa"
cp "$root/requests" "$out/initial.urls"
by_hash='^By-Hash: force$| by-hash=force( |])'
if [[ "$QA_ROUTE" == mirror ]]; then
  grep -Eq "$by_hash" "$managed"
  grep -Eq "^/$fallback_path/dists/.*/by-hash/SHA(256|512)/" "$root/requests"
  if grep -Fq "/$fallback_path/dists/$VERSION_CODENAME/main/binary-$arch/Packages" "$root/requests"; then exit 1; fi
  # Restore the old mirror source and its matching, still-fresh selection stamp.
  sudo sed -i '/^By-Hash: force$/d;s/ by-hash=force]/]/' "$managed"
  sed -i '/^By-Hash: force$/d;s/ by-hash=force]/]/' "$stamp"
  tail -n +4 "$stamp" | cmp - "$managed"
  : > "$root/requests"
  add_ppa "$tested_ppa"
  grep -Fq "/$fallback_path/dists/$VERSION_CODENAME/InRelease" "$root/requests"
  grep -Eq "$by_hash" "$managed"
  tail -n +4 "$stamp" | cmp - "$managed"
  cp "$root/requests" "$out/migrated.urls"
  : > "$root/requests"
  add_ppa "$tested_ppa"
  test ! -s "$root/requests"
else
  if grep -Eq "$by_hash" "$managed" || grep -Eq '/by-hash/|^/mirror/' "$root/requests"; then exit 1; fi
fi
grep -Fq "$expected_uri" "$managed"
test -s "$stamp"
test ! -e "$marker"
echo healthy > "$root/route"
cp "$managed" "$out/initial-source"

rotate_archive() {
  local identity="Rotated $1 <rotated-$1@example.invalid>" host dist
  sleep 1
  gpg --batch --passphrase '' --quick-generate-key "$identity" rsa2048 sign 1d
  for host in "$primary_path" "$fallback_path"; do
    dist="$ARCHIVE_ROOT/$host/dists/$VERSION_CODENAME"
    rm -f "$dist/InRelease"
    apt-ftparchive -o "APT::FTPArchive::Release::Codename=$VERSION_CODENAME" -o "APT::FTPArchive::Release::Suite=$VERSION_CODENAME" -o APT::FTPArchive::Release::Architectures=$arch -o APT::FTPArchive::Release::Components=main release "$dist" > "$root/Release"
    gpg --batch --yes --local-user "$identity" --clearsign -o "$dist/InRelease" "$root/Release"
  done
  gpg --batch --export "$identity" > "$root/$1.gpg"
}

verify_trace() {
  local mode=$1 attempts=$2 keys=$3
  cp "$root/requests" "$out/$mode.urls"
  if grep -E '/(dists|pool)/' "$root/requests" | grep -Fv "/$chosen/"; then return 1; fi
  cp "$trace_dir/calls" "$out/$mode.calls"
  diff -u <(for ((i=0;i<attempts;i++)); do echo "$expected_uri"; done) <(cut -f1 "$trace_dir/calls")
  local release_requests
  release_requests=$(grep -Fxc "/$chosen/dists/$VERSION_CODENAME/InRelease" "$root/requests")
  if [[ "$mode" == network-failure || "$mode" == failed-retry ]]; then
    # APT can retry a transient HTTP 503 within a single apt-get invocation.
    (( release_requests >= attempts ))
  else
    (( release_requests == attempts ))
  fi
  local -a expected=()
  if (( keys >= 1 )); then expected+=("/$primary_path/apt.gpg"); fi
  if (( keys == 2 )); then expected+=("/mirror/keys/sury/$tested_name.gpg"); fi
  diff -u <(for uri in "${expected[@]}"; do echo "$uri"; done) <(grep -E '/(apt\.gpg|keys/sury/)' "$root/requests" || true)
}

rotate_archive B
cp "$root/B.gpg" "$fallback_key"
if [[ "$QA_ROUTE" == mirror ]]; then cp "$packaged_key" "$primary_key"; keys=2; else cp "$root/B.gpg" "$primary_key"; keys=1; fi
export TMPDIR="$root/private-tmp"
mkdir -m 700 "$TMPDIR"
test "$(stat -c %a "$TMPDIR")" = 700
mode=first-rotation
: > "$root/requests"
: > "$trace_dir/calls"
update_ppa "$tested_ppa"
verify_trace "$mode" 2 "$keys"
cmp "$root/B.gpg" "$managed_key"
cmp "$packaged_key" "$root/initial-key.gpg"
sed "s|$packaged_key|$managed_key|" "$out/initial-source" > "$out/expected-source"
cmp "$out/expected-source" "$managed"
cmp "$managed" "$marker"
(cd "$root" && apt-get -o "Dir::Etc::sourcelist=$managed" -o Dir::Etc::sourceparts=- download sury-qa && dpkg-deb -f sury-qa*.deb Version > "$out/package-version")
[[ "$(cat "$out/package-version")" == "$version" ]]
: > "$root/requests"
: > "$trace_dir/calls"
add_ppa "$tested_ppa"
update_ppa "$tested_ppa" "$expected_uri"
update_ppa "$tested_ppa"
test ! -s "$root/requests"
test ! -s "$trace_dir/calls"
cp "$root/requests" "$out/warm.urls"

mode=network-failure
rm -f "$marker"
echo all-offline > "$root/route"
: > "$root/requests"
: > "$trace_dir/calls"
if update_ppa "$tested_ppa"; then exit 1; fi
verify_trace "$mode" 1 0
test ! -e "$marker"

rotate_archive C
echo healthy > "$root/route"
mode=other-ppa
: > "$root/requests"
: > "$trace_dir/calls"
if update_ppa unrelated/ppa "$expected_uri"; then exit 1; fi
verify_trace "$mode" 1 0
test ! -e "$marker"

mode=stale-keys
cp "$root/B.gpg" "$primary_key"
cp "$root/B.gpg" "$fallback_key"
: > "$root/requests"
: > "$trace_dir/calls"
if update_ppa "$tested_ppa" "$expected_uri"; then exit 1; fi
verify_trace "$mode" 1 2
cmp "$root/B.gpg" "$managed_key"
cmp "$out/expected-source" "$managed"
test ! -e "$stamp"
test ! -e "$marker"

mode=failed-retry
cp "$root/C.gpg" "$fallback_key"
echo auth-then-offline > "$root/route"
: > "$root/requests"
: > "$trace_dir/calls"
if update_ppa "$tested_ppa" "$expected_uri"; then exit 1; fi
verify_trace "$mode" 2 2
cmp "$root/B.gpg" "$managed_key"
cmp "$out/expected-source" "$managed"
test ! -e "$marker"

mode=next-refresh
echo healthy > "$root/route"
: > "$root/requests"
: > "$trace_dir/calls"
update_ppa "$tested_ppa" "$expected_uri"
verify_trace "$mode" 2 2
cmp "$root/C.gpg" "$managed_key"
cmp "$out/expected-source" "$managed"
cmp "$packaged_key" "$root/initial-key.gpg"
: > "$root/requests"
: > "$trace_dir/calls"
update_ppa "$tested_ppa"
test ! -s "$root/requests"
test ! -s "$trace_dir/calls"
echo "PASS $tested_name $QA_ROUTE on $VERSION_ID, verified package version $version" | tee "$out/result"

# Exercise the actual self-hosted code path on the same archive and index.
runner=self-hosted
out="$out/self-hosted"
mkdir "$out"
cmp "$managed" "$marker"
touch -d '8 days ago' "$marker"
marker_time=$(stat -c %Y "$marker")

mode=existing-marker
: > "$root/requests"
: > "$trace_dir/calls"
update_ppa "$tested_ppa"
update_ppa "$tested_ppa" "$expected_uri"
verify_trace "$mode" 2 0
cmp "$managed" "$marker"
test "$(stat -c %Y "$marker")" = "$marker_time"

mode=unmarked
rm -f "$marker"
: > "$root/requests"
: > "$trace_dir/calls"
update_ppa "$tested_ppa" "$expected_uri"
test ! -e "$marker"
update_ppa "$tested_ppa"
test ! -e "$marker"
verify_trace "$mode" 2 0

mode=network-failure
echo all-offline > "$root/route"
: > "$root/requests"
: > "$trace_dir/calls"
if update_ppa "$tested_ppa"; then exit 1; fi
test ! -e "$marker"
verify_trace "$mode" 1 0

mode=rotated
echo healthy > "$root/route"
rotate_archive D
cp "$root/D.gpg" "$fallback_key"
: > "$root/requests"
: > "$trace_dir/calls"
update_ppa "$tested_ppa"
test ! -e "$marker"
verify_trace "$mode" 2 2
cmp "$root/D.gpg" "$managed_key"
: > "$root/requests"
: > "$trace_dir/calls"
update_ppa "$tested_ppa" "$expected_uri"
test ! -e "$marker"
verify_trace after-rotation 1 0

runner=github
: > "$root/requests"
: > "$trace_dir/calls"
update_ppa "$tested_ppa"
cmp "$marker" "$managed"
update_ppa "$tested_ppa" "$expected_uri"
verify_trace hosted 1 0
echo "PASS self-hosted marker behavior for $tested_name via $QA_ROUTE on $VERSION_ID" | tee "$out/result"

out="${out%/self-hosted}/add-rotation"
mkdir "$out"
primary_uri="$sury/$tested_name/"
mirror_uri="$ppa_sp/$mirror_path/"
mirror_release="$ARCHIVE_ROOT/$fallback_path/dists/$VERSION_CODENAME/InRelease"
cp "$mirror_release" "$root/previous-mirror-release"
cp "$managed" "$out/source-before"
rotate_archive E
cp "$root/D.gpg" "$primary_key"
cp "$root/E.gpg" "$fallback_key"
rm -f "$stamp"
reset_trace() { : > "$root/requests"; : > "$trace_dir/calls"; }
record_trace() {
  cp "$root/requests" "$out/$mode.urls"
  cp "$trace_dir/calls" "$out/$mode.calls"
}
mode=reject-unverified-key
echo auth-then-offline > "$root/route"
reset_trace
if add_ppa "$tested_ppa" > "$out/$mode.log" 2>&1; then exit 1; fi
record_trace
diff -u <(printf '%s\t1\n' "$primary_uri" "$primary_uri" "$mirror_uri") "$out/$mode.calls"
diff -u <(printf '%s\n' "/$primary_path/apt.gpg" "/mirror/keys/sury/$tested_name.gpg") <(grep -E '/(apt\.gpg|keys/sury/)' "$out/$mode.urls")
cmp "$out/source-before" "$managed"
cmp "$root/D.gpg" "$managed_key"
test ! -e "$stamp"

mode=fallback-with-active-key
echo healthy > "$root/route"
cp "$root/previous-mirror-release" "$mirror_release"
cp "$root/D.gpg" "$fallback_key"
reset_trace
add_ppa "$tested_ppa"
record_trace
diff -u <(printf '%s\t1\n%s\t0\n' "$primary_uri" "$mirror_uri") "$out/$mode.calls"
grep -Fq "$mirror_uri" "$managed"
cmp "$root/D.gpg" "$managed_key"

mode=prefer-rotated-primary
rm -f "$stamp"
cp "$root/E.gpg" "$fallback_key"
if [[ "$QA_ROUTE" = primary ]]; then cp "$root/E.gpg" "$primary_key"; fi
reset_trace
add_ppa "$tested_ppa"
record_trace
diff -u <(printf '%s\t1\n%s\t0\n' "$primary_uri" "$primary_uri") "$out/$mode.calls"
if grep -Fq "/$fallback_path/dists/" "$out/$mode.urls"; then exit 1; fi
grep -Fq "$primary_uri" "$managed"
grep -Fq "$managed_key" "$managed"
cmp "$root/E.gpg" "$managed_key"
cmp "$packaged_key" "$root/initial-key.gpg"
(cd "$out" && apt-get -o "Dir::Etc::sourcelist=$managed" -o Dir::Etc::sourceparts=- download sury-qa && dpkg-deb -f sury-qa*.deb Version > package-version)
test "$(cat "$out/package-version")" = 1
reset_trace
add_ppa "$tested_ppa"
test ! -s "$trace_dir/calls" && test ! -s "$root/requests"
echo "PASS staged rotation, old-key fallback and primary preference" | tee "$out/result"
