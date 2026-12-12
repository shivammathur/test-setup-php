#!/usr/bin/env bash
set -eo pipefail
. /etc/os-release
. action/src/scripts/unix.sh
. action/src/scripts/tools/ppa.sh
runner=github
debug=release
work=$(mktemp -d)
chmod 755 "$work"
list_dir="$work/sources.list.d"
key_dir="$work/keyrings"
RUNNER_TEMP=$work
mkdir -p "$list_dir" "$key_dir"
suite=$VERSION_CODENAME
primary=https://packages.sury.org/php
mirror=https://ppa.setup-php.com/sury
legacy=https://ppa.launchpadcontent.net/ondrej/php/ubuntu
custom=https://example.org/vendor
targets() {
  apt-get -o Dir::Etc::sourcelist="$work/sources.list" -o Dir::Etc::sourceparts="$list_dir" indextargets --no-release-info --format '$(REPO_URI) $(RELEASE) $(IDENTIFIER) $(COMPONENT)' | sort -u
}
reset_sources() {
  sudo rm -f "$list_dir"/* "$work/sources.list" "$work"/os_lists_* /tmp/os_lists_refresh_vendor.{list,sources} /tmp/os_lists_refresh_setup-php-php.{list,sources}
}
assert_sources() {
  targets | tee "$work/results"
  grep -Fxq "$primary/ $suite Packages main" "$work/results"
  grep -Fxq "$custom/ $suite Packages main" "$work/results"
  ! grep -Fq "$legacy" "$work/results" || exit 1
  check_ppa ondrej/php
}
# Exercise APT with real files and confine simulated network responses to the fixture.
update_lists_helper() { echo "$1" >> "$work/updates"; [[ "$reject" != yes ]]; }
packages_index() { echo "$work/updates"; }
reject=no
add_key() { [[ "$4" = "$5" ]] || echo key | sudo tee "$5" >/dev/null; }
for format in deb deb822; do
  sources_format=$format
  for url in "$primary" "$mirror/" mirror+file:/etc/apt/setup-php-sury-mirrors.txt; do
    reset_sources
    file="$list_dir/vendor.list"
    if [[ $format == deb ]]; then
      printf 'Types: deb\nURIs: %s\nSuites: %s\nComponents: main\nSigned-By: /tmp/vendor.gpg\n' "$url" "$suite" > "$list_dir/vendor.sources"
      file="$list_dir/vendor.sources"
    else
      echo "deb [signed-by=/tmp/vendor.gpg] $url $suite main" > "$file"
    fi
    cp "$file" "$work/before"
    check_ppa ondrej/php
    [[ $check_lists_file = "$file" ]]
    add_ppa ondrej/php
    update_ppa ondrej/php
    cmp "$file" "$work/before"
    [[ $(find "$list_dir" -type f | wc -l) = 1 ]]
    targets
  done
  reset_sources
  echo "deb $primary $suite main" > "$work/sources.list"
  add_ppa ondrej/php
  [[ -z $(ls -A "$list_dir") ]]
  reset_sources
  printf 'Types: deb\nURIs: %s\nSuites: %s\nComponents: main\nEnabled: no\n' "$primary" "$suite" > "$list_dir/inactive.sources"
  echo "deb $primary other main" > "$list_dir/custom.list"
  if check_ppa ondrej/php; then exit 1; fi
  add_ppa ondrej/php
  check_ppa ondrej/php
  reset_sources
  if [[ $format == deb ]]; then
    file="$list_dir/php.list"
    printf '%s\n' '# comment' "deb $legacy $suite main" "deb-src $legacy $suite main" "deb $custom $suite main" > "$file"
  else
    file="$list_dir/php.sources"
    printf '# unrelated\n\nTypes: deb\nURIs: %s\nSuites: %s\nComponents: main\n\nTypes: deb deb-src\nURIs: %s\nSuites: %s\nComponents: main\n' "$custom" "$suite" "$legacy" "$suite" > "$file"
  fi
  cp "$file" "$work/before"
  reject=yes
  if add_ppa ondrej/php; then exit 1; fi
  cmp "$file" "$work/before"
  [[ $(find "$list_dir" -type f | wc -l) = 1 ]]
  reject=no
  add_ppa ondrej/php
  assert_sources
  grep -Fxq "$primary/ $suite Sources main" "$work/results"
  add_ppa ondrej/php
  assert_sources
  reset_sources
  echo "deb $custom $suite main" > "$list_dir/php.list"
  printf 'Types: deb\nURIs: https://example.org/tools\nSuites: %s\nComponents: main\n' "$suite" > "$list_dir/php.sources"
  sha256sum "$list_dir"/php.* > "$work/before.sha256"
  add_ppa ondrej/php
  sha256sum -c "$work/before.sha256"
  assert_sources
done
echo "APT checks passed on $suite"

# Simulate a multi-suite deb822 migration with two URIs and retained per-stanza options.
reset_sources
sources_format=deb822
cat > "$list_dir/team.sources" <<EOF
Types: deb-src
URIs: $primary
 $custom
Suites: $suite
 other
Components: main
Signed-By: /tmp/original.gpg
EOF
cp "$list_dir/team.sources" "$work/original.sources"
reject=yes
if add_ppa ondrej/php; then exit 1; fi
cmp "$list_dir/team.sources" "$work/original.sources"
reject=no
add_ppa ondrej/php
targets > "$work/targets"
cat "$work/targets"
for repo in "$primary" "$custom"; do
  for dist in "$suite" other; do grep -Fx "$repo/ $dist Sources main" "$work/targets"; done
done
[[ $(grep -c '^Signed-By: /tmp/original.gpg$' "$list_dir/team.sources") -eq 3 ]]
grep -Fx "$primary/ $suite Packages main" "$work/targets"
# Roll back changes to sources.list in its own directory if no route succeeds.
reset_sources
printf "deb %s %s main\ndeb %s %s main\n" "$primary" "$suite" "$custom" "$suite" > "$work/sources.list"
cp "$work/sources.list" "$work/before"
reject=yes
if add_ppa ondrej/php; then exit 1; fi
cmp "$work/sources.list" "$work/before"
[[ -z $(ls -A "$list_dir") ]]
