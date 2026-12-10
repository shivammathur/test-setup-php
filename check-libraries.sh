#!/bin/bash
set -eo pipefail
# Run from the checked-out cache-extensions action.
source src/scripts/cache.sh : '' 8.4 ''
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
add_brew_tap() { :; }
sudo() { return 1; }
get_dependencies() { echo 'apr apr-util icu4c@79 jpeg pcre2'; }
brew() {
  case "$1" in
    deps)
      case "${!#}" in
        jpeg) ;;
        pcre2) printf '%s\n' apr jpeg-turbo libffi icu4c@78 icu4c@79 ;;
        *) return 1 ;;
      esac ;;
    list) return 1 ;;
    install) echo "${!#}" >> "$tmp/installed" ;;
    *) return 1 ;;
  esac
}
add_library_helper() { echo "$1" >> "$3"; }
restore_library_helper() { echo "$1" >> "$tmp/restored"; }
printf '%s\n' icu4c@78 jpeg libffi pcre2 > "$tmp/expected"
for version in 5.6 7.4 8.4 8.7; do
  deps_cache_directory="$tmp/$version"
  : > "$tmp/installed"
  : > "$tmp/restored"
  setup_dependencies xdebug "$tmp"
  manifest="$deps_cache_directory/xdebug/list"
  diff -u "$tmp/expected" <(LC_ALL=C sort "$tmp/installed")
  diff -u "$tmp/expected" <(LC_ALL=C sort "$manifest")
  # A cache created by an older action can contain common PHP libraries.
  printf '%s\n' apr icu4c@79 jpeg-turbo >> "$manifest"
  setup_dependencies xdebug "$tmp"
  diff -u "$tmp/expected" <(LC_ALL=C sort "$tmp/restored")
  echo "PHP $version passed cold and warm dependency selection"
done
