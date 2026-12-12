#!/usr/bin/env bash
set -eo pipefail
export LC_ALL=C
# shellcheck source=/dev/null
. /etc/os-release
# shellcheck source=/dev/null
. qa/stock.sh
# shellcheck disable=SC2154
source_file=$list_file
[[ -s $source_file ]]
work=$(mktemp -d /tmp/apt-compat.XXXXXXXX)
chmod 755 "$work"
mkdir -p "$work"/{clean,warm}/{lists,cache}
# Use only the distro repositories for the full-update fallback. The metadata
# policy is unchanged on hosts. Also model a language-enabled persistent runner
# when the container image would normally suppress all translations.
export APT_CONFIG="$work/apt.conf"
if [[ -f /etc/apt/apt.conf.d/docker-no-languages ]]; then
  printf '#clear Acquire::Languages;\nAcquire::Languages "en";\n' > "$work/last.conf"
else
  touch "$work/last.conf"
fi
sudo() { command sudo env "APT_CONFIG=$APT_CONFIG" "$@"; }
measure() {
  local stage=$1 helper=$2 scope=$3 dir=$4
  local state="$work/$dir"
  cat > "$APT_CONFIG" <<CONFIG
Dir::Etc::main "$work/last.conf";
Dir::Etc::sourcelist "$source_file";
Dir::Etc::sourceparts "-";
Dir::State::lists "$state/lists";
Dir::Cache "$state/cache";
Acquire::Retries "3";
CONFIG
  # shellcheck source=/dev/null
  . "qa/$helper.sh"
  update_lists_helper "$scope" > "$work/$stage.log" 2>&1 || { cat "$work/$stage.log"; exit 1; }
  apt-cache show --no-all-versions hello > "$work/$stage.description"
  apt-get -s install hello > "$work/$stage.plan"
  awk '/^Inst hello /' "$work/$stage.plan" > "$work/$stage.package"
  [[ -s "$work/$stage.package" ]]
  cmp "$work/stock.package" "$work/$stage.package"
  local name counts='' n
  for name in Translation dep11 cnf Packages; do
    n=$(find "$state/lists" -maxdepth 1 -type f -iname "*$name*" | wc -l)
    counts+=" $name=$n"
  done
  echo "INDEXES $stage$counts greeting=$(grep -c 'friendly greeting' "$work/$stage.description" || true)"
  grep -E '^Description(-en)?:' "$work/$stage.description" || true
}
measure stock stock "$source_file" warm
measure warm fast "$source_file" warm
measure fallback fast '' warm
measure restored stock '' warm
measure cold fast "$source_file" clean
