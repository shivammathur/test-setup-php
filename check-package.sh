#!/usr/bin/env bash
set -euo pipefail
source <(sed -n '/^check_package() {/,/^}/p' "${SOURCE_ROOT:-/source}/src/scripts/linux.sh")
repo=$(mktemp -d)
chmod 755 "$repo"
mkdir -p "$repo/lists/partial" "$repo/preferences.d" "$repo/sources.list.d"
touch "$repo/status"
native_arch=$(dpkg --print-architecture)
cat > "$repo/config" <<EOF
Dir::Etc::sourcelist "$repo/sources.list";
Dir::Etc::sourceparts "$repo/sources.list.d";
Dir::Etc::preferences "$repo/preferences";
Dir::Etc::preferencesparts "$repo/preferences.d";
Dir::State::status "$repo/status";
Dir::State::lists "$repo/lists";
Dir::Cache::pkgcache "";
Dir::Cache::srcpkgcache "";
EOF
export APT_CONFIG="$repo/config"
printf 'deb [trusted=yes] file:%s ./\n' "$repo" > "$repo/sources.list"
cat > "$repo/preferences" <<EOF
Package: qa-blocked
Pin: version *
Pin-Priority: -1
EOF
for item in "qa-native 1 $native_arch" 'qa-all 1 all' "qa-transition 1 $native_arch" 'qa-transition 2 all' "qa-blocked 1 $native_arch"; do
  read -r name version architecture <<< "$item"
  cat >> "$repo/Packages" <<EOF
Package: $name
Version: $version
Architecture: $architecture
Maintainer: Test <test@example.invalid>
Filename: $name-$version.deb
Size: 1
Description: Package candidate fixture

EOF
done
apt-get update > "$repo/update.log" 2>&1 || { cat "$repo/update.log"; exit 1; }
assert_result() {
  local expected=$1 result=0
  shift
  check_package "$@" || result=$?
  test "$result" = "$expected" || { echo "FAIL: $* returned $result, expected $expected"; exit 1; }
  echo "PASS: $* => $result"
}
assert_result 0 qa-native
assert_result 0 qa-native "$native_arch"
assert_result 0 qa-all
assert_result 0 qa-all all
assert_result 1 qa-all "$native_arch"
assert_result 0 qa-transition
assert_result 1 qa-transition "$native_arch"
assert_result 1 qa-blocked
assert_result 1 qa-does-not-exist
apt-cache policy qa-blocked | grep 'Candidate: (none)'
apt-cache policy qa-blocked | grep -q Candidate
echo "Confirmed old check incorrectly accepts Candidate: (none); new check rejects it ($native_arch)"
