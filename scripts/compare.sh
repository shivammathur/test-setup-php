#!/usr/bin/env bash
# A = develop, B = per-update patch, C = patch plus the rest of the linked APT settings.
set -eo pipefail
export LC_ALL=C
order=$1
root=$(mktemp -d /tmp/setup-php-apt.XXXXXXXX)
chmod 755 "$root"
# shellcheck source=/dev/null
. /etc/os-release
# shellcheck source=/dev/null
. setup-php/src/scripts/unix.sh
ppa=setup-php/src/scripts/tools/ppa.sh
# shellcheck source=/dev/null
. "$ppa"
export runner=github
add_ppa ondrej/php || { echo "Could not configure PHP repository"; exit 1; }
check_ppa ondrej/php
# shellcheck disable=SC2154
ubuntu_list=$list_file
# shellcheck disable=SC2154
php_list=$check_lists_file
[[ -s "$ubuntu_list" && -s "$php_list" ]]
cat "$ubuntu_list" "$php_list"
cp "$ppa" "$root/baseline.sh"
git -C setup-php apply ../scripts/faster-apt.patch

measure() (
  local repository=$1 variant=$2 list=$3 package=$4
  local dir="$root/$repository-$variant"
  mkdir -p "$dir/lists" "$dir/cache"
  local -a isolation=(-o "Dir::State::lists=$dir/lists" -o "Dir::Cache=$dir/cache")
  local -a extra=()
  if [[ $variant == A ]]; then
    # shellcheck source=/dev/null
    . "$root/baseline.sh"
  else
    # shellcheck source=/dev/null
    . "$ppa"
    if [[ $variant == C ]]; then
      extra=(-o Acquire::PDiffs=false
        -o Acquire::IndexTargets::deb::DEP-11-icons::DefaultEnabled=false
        -o Acquire::IndexTargets::deb::DEP-11-icons-small::DefaultEnabled=false
        -o Acquire::IndexTargets::deb::DEP-11-icons-hidpi::DefaultEnabled=false)
    fi
  fi
  # Route only this helper's updates to the per-trial cache.
  # shellcheck disable=SC2329
  sudo() {
    [[ $1 == apt-get && $2 == update ]] || return 1
    command sudo "$@" "${isolation[@]}" "${extra[@]}"
  }
  local phase start elapsed size
  for phase in cold warm; do
    start=$(date +%s%N)
    update_lists_helper "$list" > "$dir/$phase.log" 2>&1 || { cat "$dir/$phase.log"; exit 1; }
    elapsed=$(( ($(date +%s%N) - start) / 1000000 ))
    size=$(command sudo du -sb "$dir/lists" | cut -f1)
    cat "$dir/$phase.log"
    echo "MEASURE $repository $variant $phase $elapsed $size"
  done

  cd "$dir"
  local -a source_opts=("${isolation[@]}" -o "Dir::Etc::sourcelist=$list" -o Dir::Etc::sourceparts=-)
  local candidate
  candidate=$(apt-cache "${source_opts[@]}" madison "$package" | awk 'NR == 1 {print $3}')
  [[ -n $candidate ]]
  apt-get "${source_opts[@]}" download "$package=$candidate"
  [[ $(dpkg-deb -f ./*.deb Package) == "$package" && $(dpkg-deb -f ./*.deb Version) == "$candidate" ]]
  sha256sum ./*.deb | cut -d' ' -f1 > package.sha256
  echo "PACKAGE $repository $variant $package $candidate $(cat package.sha256)"
)
for ((i=0; i<3; i++)); do
  variant=${order:i:1}
  measure ubuntu "$variant" "$ubuntu_list" hello
  measure sury "$variant" "$php_list" php8.2-cli
done
for repository in ubuntu sury; do
  for variant in B C; do
    cmp "$root/$repository-A/package.sha256" "$root/$repository-$variant/package.sha256"
  done
done
