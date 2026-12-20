#!/bin/bash
# Exercise the macOS helpers without changing the runner's Homebrew installation.
set -e
src="$PWD/src"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export version=8.1 semver=8.1.34 debug=release ts=nts fail_fast=true
brew_prefix=$work/brew ext_dir=$work/ext tap_dir=$work/taps
export php_tap=php ext_tap=extensions
# shellcheck disable=SC2034
brew_opts=(-f)
mkdir -p "$ext_dir" "$tap_dir/$ext_tap/Formula"
# Load the functions without running setup_php and isolate the PHP module cache.
. "$src/scripts/unix.sh"
sed -e '/^# Variables/,$d' -e "s|/tmp/|$work/|g" "$src/scripts/darwin.sh" > "$work/darwin.sh"
sed "s|/tmp/|$work/|g" "$src/scripts/extensions/add_extensions.sh" > "$work/add_extensions.sh"
. "$work/darwin.sh"
. "$work/add_extensions.sh"

php() { cat "$work/modules"; }
add_brew_tap() { :; }
patch_brew() { :; }
update_dependencies() { touch "$work/refreshed"; }
sudo() {
  # The first copy of ast fails until its individual retry.
  if [[ $2 == */ast.so && ! -f $work/ast.retry ]]; then return 1; fi
  "$@"
}
brew() {
  # Both the batch and the individual link of excimer require a refresh.
  [[ $1 == link && ( "$*" != *excimer* || -f $work/refreshed ) ]]
}
safe_brew() {
  local formula module i
  shift 3
  for formula in "$@"; do
    module=${formula##*/}
    module=${module%@*}
    mkdir -p "$brew_prefix/opt/$module@$version"
    echo "$module" > "$brew_prefix/opt/$module@$version/$module.so"
    echo "$module" >> "$work/modules"
    if [ "$#" -eq 1 ]; then touch "$work/$module.retry"; fi
  done
  # A silent install must report a loaded extension before Brew exits.
  if [ "$#" -gt 1 ]; then
    for ((i=0; i<50; i++)); do
      if grep -q 'protobuf.*Installed and enabled' "$work/log"; then
        touch "$work/live"
        return 0
      fi
      sleep 0.1
    done
    return 1
  fi
}

printf '%s\n' 'Warning: PHP Startup: redis: Unable to initialize module' 'Zend OPcache' 'mysqli' 'ionCube Loader' > "$work/modules"
if check_extension redis; then exit 1; fi
for module in opcache mysql ioncube; do check_extension "$module"; done
for module in excimer ast protobuf; do touch "$tap_dir/$ext_tap/Formula/$module@$version.rb"; done
prepare_brew_extensions excimer ast protobuf > "$work/log"
cat "$work/log"
test -f "$work/live"
test -f "$work/refreshed"
test -f "$work/excimer.retry"
test -f "$work/ast.retry"
test ! -f "$work/protobuf.retry"
for module in excimer ast protobuf; do
  brew_extension_reported "$module"
  cmp "$brew_prefix/opt/$module@$version/$module.so" "$ext_dir/$module.so"
  test "$(grep -c "$module.*Installed and enabled" "$work/log")" -eq 1
done
# Older PHP, debug and thread-safe variants must stay on individual handlers.
for mode in old debug zts; do
  (
    case "$mode" in old) version=5.5 ;; debug) debug=debug ;; zts) ts=zts ;; esac
    safe_brew() { touch "$work/unexpected"; return 1; }
    prepare_brew_extensions protobuf excimer
    test ! -f "$work/unexpected"
    test "${#brew_reported[@]}" -eq 0
  )
done
# Persistent link and copy failures must propagate even for loaded modules.
for mode in broken-link broken-copy; do
  (
    rm -rf "$brew_prefix/opt" "$ext_dir"
    mkdir "$ext_dir"
    : > "$work/modules"
    safe_brew() {
      for module in excimer ast; do
        mkdir -p "$brew_prefix/opt/$module@$version"
        echo "$module" > "$brew_prefix/opt/$module@$version/$module.so"
        echo "$module" >> "$work/modules"
      done
    }
    brew() { [[ "$mode" != broken-link || "$*" != *excimer* ]]; }
    sudo() {
      if [[ $mode == broken-copy && $2 == */excimer.so ]]; then return 1; fi
      "$@"
    }
    if (prepare_brew_extensions excimer ast) > "$work/error" 2>&1; then exit 1; fi
    grep -q 'Could not link or copy excimer' "$work/error"
    echo "Verified fail-fast with $mode"
  )
done
