#!/usr/bin/env bash
set -eo pipefail
revision=$1
. /etc/os-release
# shellcheck disable=SC1090
. "$GITHUB_WORKSPACE/$revision/src/scripts/unix.sh"
# shellcheck disable=SC1090
. "$GITHUB_WORKSPACE/$revision/src/scripts/tools/ppa.sh"
runner=github
debug=release
trace_dir=/var/tmp/ppa-benchmark
sudo install -d -m 755 "$trace_dir"
for f in calls apt.log; do sudo install -o "$(id -un)" -m 644 /dev/null "$trace_dir/$f"; done
measure() {
  local operation=$1 start_ns end_ns rc=0 srcfile origin has_index=0 target_count errors targets
  shift
  : > "$trace_dir/calls"
  start_ns=$(date +%s%N)
  "$@" >"results/$revision-$operation.log" 2>&1 || rc=$?
  end_ns=$(date +%s%N)
  srcfile=$(grep -lE '(launchpad(content)?\.net|setup-php\.com)/ondrej/php/ubuntu|packages\.sury\.org/php|ppa\.setup-php\.com/sury' /etc/apt/sources.list.d/* | head -1 || true)
  origin=none
  if [[ -n "$srcfile" ]]; then
    origin=$(awk '/^URIs:/ {print $2} /^deb / {for(i=2;i<=NF;i++) if ($i ~ /^https?:/) print $i}' "$srcfile" | head -1)
    while read -r index; do
      if [[ -s "$index" ]]; then has_index=1; break; fi
    done < <(/usr/bin/apt-get -o "Dir::Etc::sourcelist=$srcfile" -o Dir::Etc::sourceparts=- indextargets --format '$(FILENAME)' 'Identifier: Packages')
  fi
  selected_url=$origin
  target_count=$(wc -l < "$trace_dir/calls")
  errors=$(awk '{r+=$2} END {print r+0}' "$trace_dir/calls")
  targets=$(cut -f1 "$trace_dir/calls" | paste -sd, -)
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%d\t%d\t%s\n' "$VERSION_ID" "$PAIR" "$revision" "$operation" "$(( (end_ns - start_ns) / 1000000 ))" "$rc" "$origin" "$has_index" "$target_count" "$errors" "${targets:--}" >>results/timings.tsv
}
measure add-cold add_ppa ondrej/php
measure add-repeat add_ppa ondrej/php
for mode in explicit default; do
  reset_lists
  args=(ondrej/php)
  if [[ "$mode" == explicit ]]; then
    [[ "$selected_url" != none ]] || { echo 'Cannot benchmark targeted update without a source'; exit 1; }
    args+=("$selected_url")
  fi
  measure "update-$mode-cold" update_ppa "${args[@]}"
  measure "update-$mode-repeat" update_ppa "${args[@]}"
done
cp "$trace_dir/apt.log" "results/$revision-apt.log"
