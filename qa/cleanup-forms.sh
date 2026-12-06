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

# Verify the raw bytes and file metadata through a relative source-file symlink.
cfg="$work/vendor.cfg"
link="$list_dir/linked.sources"
ln -s ../vendor.cfg "$link"
printf 'Types: deb\r\nuRis: %s\t%s/\t%s-extra\r\n# keep\r\n %s/\r\nSuites: stable\r\nX-Ref: %s' "$vendor" "https:$target" "https:$target" "http:$target" "https:$target" > "$cfg"
printf 'Types: deb\r\nuRis: %s\t%s-extra\r\n# keep\r\nSuites: stable\r\nX-Ref: %s' "$vendor" "https:$target" "https:$target" > "$work/expected-bytes"
chmod 640 "$cfg"
metadata=$(stat -c '%a:%u:%g' "$cfg")
cleanup
[[ -L "$link" && "$link" -ef "$cfg" && "$(stat -c '%a:%u:%g' "$cfg")" == "$metadata" ]]
cmp "$work/expected-bytes" "$cfg"

# A failed rewrite must preserve the symlink target, its marker and its metadata.
printf 'Types: deb\nURIs: %s %s\nSuites: stable\nComponents: main\n' "https:$target" "$vendor" > "$cfg"
cp "$cfg" "$work/initial"
marker="$RUNNER_TEMP/os_lists_linked.sources"
touch "$marker"
for failure in parse write rename; do
  (
    if [[ "$failure" == parse ]]; then
      filter_deb822_uris() { printf 'partial output\n'; return 1; }
    fi
    sudo() {
      case "$failure/$1" in
        write/tee) /usr/bin/sudo tee "$2" <<< partial >/dev/null; return 1 ;;
        rename/mv) return 1 ;;
      esac
      /usr/bin/sudo "$@"
    }
    if remove_list_entry "$link" "$target"; then exit 1; fi
  )
  cmp "$cfg" "$work/initial"
  [[ -L "$link" && -e "$marker" && "$(stat -c '%a:%u:%g' "$cfg")" == "$metadata" ]]
  if compgen -G "$cfg.????????" > /dev/null; then exit 1; fi
done
remove_list_entry "$link" "$target"
[[ ! -e "$marker" ]]
grep -Fx "URIs: $vendor" "$cfg"
