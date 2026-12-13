#!/bin/bash
# Read just the verified definitions. Never run the install transaction.
source "$1" || exit 1
shift
mode=$1
shift
case "$mode" in
  setup)
    version=$1 build=release ts=nts d=$2
    php_darwin_package_context || exit 1
    [ "$(uname -m)" = "$arch" ] || exit 1
    php_darwin_package_inventory "$d" || exit 1
    php_darwin_read_config archive-paths > "$d/roots" || exit 1
    printf '%s\n' "$expected_prefix" > "$d/prefix"
    printf '%s\n' "$internal_metadata_path" > "$d/metadata"
    printf '%s\n' "$internal_metadata_path" "$pear_path" "$tap_snapshot" >> "$d/managed-paths.txt"
    LC_ALL=C sort -u -o "$d/managed-paths.txt" "$d/managed-paths.txt" || exit 1
    php_darwin_select_ruby
    printf '%s\n' "$PHP_DARWIN_RUBY" > "$d/ruby"
    ;;
  inventory)
    d=$1 prefix=$2
    php_darwin_existing_paths "$prefix" "$d/exclude" "$d/roots" "$d/kegs" "$d/managed-paths.txt" "$d/package-kegs.txt" || exit 1
    php_darwin_install_state plan "$prefix" "$d/packages.tsv" "$d/kegs" "$d/changed" "$d/linked" "$d/preserved" "$d/links.tsv" || exit 1
    ;;
  extract)
    function /usr/bin/curl() {
      printf '%s\n' "$6" >> "$RANGE_LOG"
      command /usr/bin/curl "$@"
    }
    exec 9>&1
    tar() {
      local rc=0
      if [[ " $* " == *' -xkmpf - '* ]]; then
        printf 'start %s %s\n' "${WORKER:-0}" "$8" >&9
        command tar "$@" || rc=$?
        printf 'end %s\n' "${WORKER:-0}" >&9
        return "$rc"
      fi
      command tar "$@"
    }
    php_darwin_extract "$@"
    ;;
  *) exit 2 ;;
esac
