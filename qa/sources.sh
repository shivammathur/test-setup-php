#!/usr/bin/env bash
set -eo pipefail
. /etc/os-release
. action/src/scripts/unix.sh
. action/src/scripts/tools/ppa.sh
route=$1
work=$(mktemp -d)
chmod 755 "$work"
export RUNNER_TEMP="$work" APT_CONFIG="$work/apt.conf"
mkdir "$work/index"
printf 'Dir::State::lists "%s";\nDir::Cache::pkgcache "";\nDir::Cache::srcpkgcache "";\n' "$work/index" > "$APT_CONFIG"
sudo() { /usr/bin/sudo env "APT_CONFIG=$APT_CONFIG" "$@"; }
debug=release runner=github
old="$lpc_ppa/ondrej/php/ubuntu" pkg=php8.3
if [[ $route != live ]]; then
  bash qa/archive.sh
  web="$work/qa-web"
  mkdir "$web/primary"
  cp "$web/keys/sury/php.gpg" "$web/sury/apt.gpg"
  if [[ $route != mirror ]]; then ln -s "$web/sury" "$web/primary/php"; fi
  python3 -m http.server 18444 --bind 127.0.0.1 --directory "$web" > "$work/server.log" 2>&1 &
  pid=$!
  trap 'kill "$pid" 2>/dev/null || true' EXIT
  base=http://127.0.0.1:18444
  sury="$base/primary" ppa_sp="$base" sp="$base/old"
  curl -fsS --retry 5 --retry-connrefused "$base/sury/apt.gpg" -o /dev/null
  old="$sp/ondrej/php/ubuntu" pkg=qa-php-archive
fi
for sources_format in deb822 deb; do
  list_dir="$work/$sources_format/sources" key_dir="$work/$sources_format/keys"
  mkdir -p "$list_dir" "$key_dir"
  if [[ $route != live ]]; then cp "$web/sury/apt.gpg" "$key_dir/debsuryorg-archive-keyring.gpg"; fi
  setup() (
    if [[ $route == direct ]]; then add_ppa_sp_mirror ondrej/php
    elif [[ $route == debian ]]; then ID=debian ID_LIKE=debian; set_base_version() { :; }; add_ppa ondrej/php
    else add_ppa ondrej/php
    fi
  )
  opts=(-o "Dir::Etc::sourceparts=$list_dir" -o Dir::Etc::sourcelist=-)
  # Start by caching a binary-only selection. Then simulate a restored legacy source.
  echo "deb $old $VERSION_CODENAME main" > "$list_dir/old.list"
  setup
  bins=$(apt-get "${opts[@]}" indextargets --format '$(FILENAME)' 'Identifier: Packages')
  [[ -s "$bins" ]]
  [[ -z "$(apt-get "${opts[@]}" indextargets --no-release-info --format '$(FILENAME)' 'Identifier: Sources')" ]]
  if [[ $sources_format == deb822 ]]; then
    cat > "$list_dir/old.sources" <<EOF
Types: deb
 deb-src
URIs: $old
Suites: $VERSION_CODENAME
Components: main

Types: deb-src
URIs: $old
Suites: $VERSION_CODENAME
Components: disabled
Enabled: no
EOF
  else
    printf '# deb-src %s %s disabled\ndeb-src %s %s main\n' "$old" "$VERSION_CODENAME" "$old" "$VERSION_CODENAME" > "$list_dir/old.list"
  fi
  setup
  if [[ $route == direct ]]; then
    rc=0
    output=$(setup) || rc=$?
    [[ $rc -eq 1 && "$output" == *"Repository sp/php (main) already exists"* ]]
  else
    setup
  fi
  idx=$(apt-get "${opts[@]}" indextargets --format '$(FILENAME)' 'Identifier: Sources')
  [[ -s "$idx" ]]
  output=$(apt-cache "${opts[@]}" showsrc "$pkg")
  grep -Fx "Package: $pkg" <<< "$output" >/dev/null
  grep -RE 'Types: deb deb-src|^deb-src ' "$list_dir"
  printf 'PASS %s/%s: %s has source records in %s\n' "$route" "$sources_format" "$pkg" "$idx"
done
bash qa/component-scope.sh
