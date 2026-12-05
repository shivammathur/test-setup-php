#!/usr/bin/env bash
set -Eeo pipefail
trap 'echo "Failure at $LINENO during ${archive:-setup}/${debug:-setup}" >&2' ERR
. /etc/os-release
. "$GITHUB_WORKSPACE/action/src/scripts/unix.sh"
. "$GITHUB_WORKSPACE/action/src/scripts/tools/ppa.sh"
runner=$RUNNER_MODE
work=$(mktemp -d)
chmod 755 "$work"
export RUNNER_TEMP="$work" APT_CONFIG="$work/config"
mkdir -p "$work/index"
printf 'Dir::State::lists "%s";\nDir::Cache::pkgcache "";\n' "$work/index" > "$APT_CONFIG"
sudo() { /usr/bin/sudo env "APT_CONFIG=$APT_CONFIG" "$@"; }
bash qa/archive.sh
web="$work/qa-web"
ln -s sury "$web/apache2"
cp "$web/keys/sury/php.gpg" "$web/keys/sury/apache2.gpg"
cp "$web/keys/sury/php.gpg" "$web/sury/apt.gpg"
python3 -m http.server 18445 --bind 127.0.0.1 --directory "$web" > "$work/http.log" 2>&1 &
pid=$!
trap 'kill "$pid" 2>/dev/null || true' EXIT
ppa_sp=http://127.0.0.1:18445
curl -fsS --retry 5 --retry-connrefused "$ppa_sp/sury/apt.gpg" -o /dev/null
sources_format=$(get_sources_format)
for archive in php apache2; do
  for debug in release debug; do
    list_dir="$work/$archive-$debug/lists" key_dir="$work/$archive-$debug/keys"
    mkdir -p "$list_dir" "$key_dir"
    add_ppa_sp_mirror "ondrej/$archive"
    path="$list_dir/sp-$ID-$archive-$VERSION_CODENAME.$(get_sources_extension "$sources_format")"
    grep -Eq '^By-Hash: force$| by-hash=force( |])' "$path"
    sections=$(sed -nE 's/^Components: (.*)/\1/p;s/^deb .*\] [^ ]+ [^ ]+ (.*)/\1/p' "$path")
    if [[ "$debug" == debug ]]; then [[ "$sections" == 'main/debug main' ]]; else [[ "$sections" == main ]]; fi
    opts=(-o "Dir::Etc::sourcelist=$path" -o Dir::Etc::sourceparts=-)
    for section in $sections; do
      index=$(apt-get "${opts[@]}" indextargets --format '$(FILENAME)' 'Identifier: Packages' "Component: $section")
      [[ -s "$index" ]]
    done
    (cd "$work" && apt-get "${opts[@]}" download qa-php-archive && test "$(dpkg-deb -f qa-php-archive*.deb Version)" == 1.0 && rm qa-php-archive*.deb)
    echo "PASS $archive $debug ($sections)"
  done
done
