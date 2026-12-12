#!/usr/bin/env bash
set -eo pipefail
# shellcheck source=/dev/null
. /etc/os-release
# shellcheck source=/dev/null
. action/src/scripts/unix.sh
export runner=github
check_archive() (
  local mode=$1 package=$2
  shift 2
  # shellcheck source=/dev/null
  . "qa/$mode.sh"
  local base
  base=$(mktemp -d /tmp/apt-tool.XXXXXXXX)
  chmod 755 "$base"
  export APT_CONFIG="$base/config" RUNNER_TEMP="$base/tmp"
  list_dir="$base/sources"
  key_dir="$base/keys"
  mkdir "$list_dir" "$key_dir" "$RUNNER_TEMP" "$base/index" "$base/cache"
  printf 'Dir::State::lists "%s/index";\nDir::Cache "%s/cache";\n' "$base" "$base" > "$APT_CONFIG"
  # shellcheck disable=SC2329
  sudo() { command sudo env "APT_CONFIG=$APT_CONFIG" "$@"; }
  "$@" > "$base/run.log" 2>&1 || { tail -10 "$base/run.log"; return 1; }
  local sources=("$list_dir"/*)
  # add_list shares its per-URL stamp in /tmp even with independent APT caches.
  # Force a fresh update in a new directory for both arms using the exact helper.
  mkdir "$base/cold"
  printf 'Dir::State::lists "%s/cold";\n' "$base" >> "$APT_CONFIG"
  update_lists_helper "${sources[0]}" || return 1
  local -a opts=(-o "Dir::Etc::sourcelist=${sources[0]}" -o Dir::Etc::sourceparts=- -o Dir::State::status=/dev/null)
  apt-cache "${opts[@]}" madison "$package" | awk 'NR == 1 {print $3}' > "$results/$mode"
  [[ -s "$results/$mode" ]]
)
probe() {
  local results
  results=$(mktemp -d)
  for mode in stock fast; do
    if ! check_archive "$mode" "$@"; then echo unavailable > "$results/$mode"; fi
    echo "ARCHIVE $1 $mode $(cat "$results/$mode")"
  done
  if grep -qFx unavailable "$results/stock" "$results/fast"; then failed=1; fi
  cmp "$results/stock" "$results/fast" || failed=1
}
failed=0
probe apache2 add_ppa ondrej/apache2
probe bazel add_list bazel/apt https://storage.googleapis.com/bazel-apt https://releases.bazel.build/bazel-release.pub.gpg stable jdk1.8
probe cmake add_list cmake https://apt.kitware.com/ubuntu/ https://apt.kitware.com/keys/kitware-archive-latest.asc "$VERSION_CODENAME" main
probe blackfire add_list debian/blackfire http://packages.blackfire.io/debian https://packages.blackfire.io/gpg.key any main
exit "$failed"
