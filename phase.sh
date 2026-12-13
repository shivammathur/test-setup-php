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
    php_darwin_package_postinstall >> "$d/managed-paths.txt" || exit 1
    LC_ALL=C sort -u -o "$d/managed-paths.txt" "$d/managed-paths.txt" || exit 1
    php_darwin_select_ruby
    printf '%s\n' "$PHP_DARWIN_RUBY" > "$d/ruby"
    ;;
  control|fused)
    d=$1 prefix=$2 out=$3
    plan=(plan "$prefix" "$d/packages.tsv" "$out/kegs" "$out/changed" "$out/linked" "$out/preserved" "$d/links.tsv")
    if [ "$mode" = control ]; then
      php_darwin_existing_paths "$prefix" "$out/exclude" "$d/roots" "$out/kegs" "$d/managed-paths.txt" "$d/package-kegs.txt" || exit 1
      php_darwin_install_state "${plan[@]}"
    else
      php_darwin_install_state "${plan[@]}" "$out/exclude" "$d/roots" "$d/managed-paths.txt" "$d/package-kegs.txt"
    fi
    ;;
  extract)
    # Require actual range workers, including a successful curl probe.
    function /usr/bin/curl() {
      printf '%s\n' "$6" >> "$RANGE_LOG"
      command /usr/bin/curl "$@"
    }
    php_darwin_extract "$@"
    ;;
  *) exit 2 ;;
esac
