#!/usr/bin/env bash
set -eo pipefail
. /etc/os-release
. "$GITHUB_WORKSPACE"/action/src/scripts/unix.sh
. "$GITHUB_WORKSPACE"/action/src/scripts/tools/ppa.sh
runner=self-hosted
export RUNNER_TEMP=/tmp/qa-migration
mkdir -p "$RUNNER_TEMP"
bash "$GITHUB_WORKSPACE"/qa/archive.sh
web="$RUNNER_TEMP/qa-web"
mkdir "$web/primary"
ln -s ../sury "$web/primary/php"
cp "$web/keys/sury/php.gpg" "$web/sury/apt.gpg"
python3 -m http.server 18763 --bind 127.0.0.1 --directory "$web" > "$RUNNER_TEMP/server.log" 2>&1 &
pid=$!
trap 'kill "$pid" 2>/dev/null || true' EXIT
sury=http://127.0.0.1:18763/primary
ppa_sp=http://127.0.0.1:18763
sp=http://127.0.0.1:18763/alias
curl -fsS --retry 4 --retry-connrefused "$sury/php/apt.gpg" -o /dev/null
sources_format=$(get_sources_format)
list_dir="$RUNNER_TEMP/sources"
key_dir="$RUNNER_TEMP/keys"
mkdir -p "$list_dir" "$key_dir"
for debug in release debug; do
  for attempt in 1 2; do
    write_list "$sources_format" legacy/php "$ppa_sp/ondrej/php/ubuntu" "$VERSION_CODENAME" main "$web/keys/sury/php.gpg"
    write_list "$sources_format" alias/php "$sp/ondrej/php/ubuntu" "$VERSION_CODENAME" main "$web/keys/sury/php.gpg"
    add_ppa ondrej/php
    if grep -lrF '/ondrej/php/ubuntu' "$list_dir"; then exit 1; fi
    mapfile -t sources < <(find "$list_dir" -type f)
    [[ ${#sources[@]} == 1 ]]
    grep -Fq "$sury/php/" "${sources[0]}"
    opts=(-o "Dir::Etc::sourcelist=${sources[0]}" -o Dir::Etc::sourceparts=- -o Dir::State::status=/dev/null)
    apt-get "${opts[@]}" -o APT::Update::Error-Mode=any update
    if [[ $debug == debug ]]; then grep -Fq main/debug "${sources[0]}"; fi
    (cd "$RUNNER_TEMP" && apt-get "${opts[@]}" download qa-php-archive)
    [[ $(dpkg-deb -f "$RUNNER_TEMP"/qa-php-archive*.deb Version) == 1.0 ]]
    rm "$RUNNER_TEMP"/qa-php-archive*.deb
  done
done
if grep -E 'GET .*/(ondrej/php/ubuntu|keys/ondrej/)' "$RUNNER_TEMP/server.log"; then exit 1; fi
echo "$VERSION_CODENAME release/debug, initial/repeated setup: downloaded signed package; retired endpoints received zero requests."

runner=self-hosted
eval "$(declare -f update_lists_helper | sed '1s/update_lists_helper/unwrapped_update_lists_helper/')"
update_lists_helper() {
  echo "$1" >> "$RUNNER_TEMP/calls"
  unwrapped_update_lists_helper "$@"
}
before=$(wc -l < "$RUNNER_TEMP/server.log")
for debug in release debug; do
  : > "$RUNNER_TEMP/calls"
  add_ppa ondrej/php
  diff -u <(echo "${sources[0]}") "$RUNNER_TEMP/calls"
  grep -Fq main/debug "${sources[0]}"
done
test "$(tail -n +"$((before+1))" "$RUNNER_TEMP/server.log" | grep -c "GET /primary/php/dists/$VERSION_CODENAME/InRelease")" = 2
(cd "$RUNNER_TEMP" && apt-get "${opts[@]}" download qa-php-archive && test "$(dpkg-deb -f qa-php-archive*.deb Version)" = 1.0)
echo "PASS self-hosted $VERSION_CODENAME: each repeat refreshed the selected source exactly once; downloaded qa-php-archive 1.0"
