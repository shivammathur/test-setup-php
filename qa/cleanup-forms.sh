#!/usr/bin/env bash
set -eo pipefail
. /etc/os-release
. "$GITHUB_WORKSPACE/action/src/scripts/tools/ppa.sh"
work=$(mktemp -d)
list_dir="$work/sources" key_dir="$work/keys" RUNNER_TEMP="$work/stamps"
mkdir -p "$list_dir" "$key_dir" "$RUNNER_TEMP"
target=//archive.test/ondrej/php/ubuntu
vendor=https://vendor.test/packages
cleanup() { remove_list ondrej/php "$target" excluded.list; }
record() { printf '%s\n' "$*" >> "$GITHUB_WORKSPACE/results/forms-passed"; }
for ext in list sources; do
  file="$list_dir/php.$ext"
  if [[ "$ext" == list ]]; then
    printf '\n  deb-src [arch=amd64 signed-by=/test.gpg] http:%s/ stable main\r\n\n' "$target" > "$file"
  else
    printf '\r\nTypes: deb\r\nuRis:\r\n# Continued field\r\n https:%s/\r\nSuites: stable\r\nComponents: main\r\n \t\r\n' "$target" > "$file"
  fi
  cp "$file" "$work/only"
  touch "$RUNNER_TEMP/os_lists_php.$ext" "/tmp/os_lists_refresh_php.$ext"
  cleanup
  [[ ! -e "$file" && ! -e "$RUNNER_TEMP/os_lists_php.$ext" && ! -e "/tmp/os_lists_refresh_php.$ext" ]]
  record "$ext: PHP only; file and markers removed"
  if [[ "$ext" == list ]]; then
    { echo "# Reference to https:$target"; echo "deb https:$target-other stable main"; echo "deb $vendor stable main"; } > "$work/vendor"
  else
    printf 'Types: deb\nURIs: %s\nSuites: stable\nComponents: main\nX-Comment: https:%s\n\n' "$vendor" "$target" > "$work/vendor"
  fi
  cat "$work/only" "$work/vendor" "$work/only" > "$file"
  cleanup
  sed '/^[[:space:]]*$/d' "$file" > "$work/actual"
  sed '/^[[:space:]]*$/d' "$work/vendor" > "$work/expected"
  cmp "$work/expected" "$work/actual"
  cp "$file" "$work/survivor"
  cleanup
  cmp "$file" "$work/survivor"
  record "$ext: two PHP entries removed; vendor and URL references preserved on repeat"
  printf '# retained comment\n\n' > "$file"
  cat "$work/only" >> "$file"
  cleanup
  grep -Fx '# retained comment' "$file"
  record "$ext: standalone comment preserved"
done
for suffix in excluded.list backup.list.save; do
  echo "deb https:$target stable main" > "$list_dir/$suffix"
done
cleanup
for suffix in excluded.list backup.list.save; do grep -Fx "deb https:$target stable main" "$list_dir/$suffix"; done
record 'excluded source and inactive backup preserved'
