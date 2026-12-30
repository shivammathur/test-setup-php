#!/usr/bin/env bash
set -euo pipefail
test "$(uname -m)" = x86_64
test "$PHP_VERSION" = 8.6 || test "$PHP_VERSION" = 8.7
test "$(git -C .action rev-parse HEAD)" = c91f2a269170e088f7ac26baf75b2ed61772ce8a
prefix=$(brew --prefix)
test -x "$prefix/opt/autoconf/bin/autoconf"
test -x "$prefix/opt/pkgconf/bin/pkgconf"
test -x "$prefix/opt/pkgconf/bin/pkg-config"
test -x "$(php-config --prefix)/bin/php-config"
test -x "$(php-config --prefix)/bin/phpize"
"$prefix/opt/autoconf/bin/autoconf" --version | sed -n "1p"
"$prefix/opt/pkgconf/bin/pkg-config" --version
"$(php-config --prefix)/bin/phpize" --version
brew list --versions | sort > "$RUNNER_TEMP/before-tap.txt"
python3 - <<'PY'
from pathlib import Path
p=Path('.action/src/scripts/darwin.sh')
s=p.read_text()
needle='  local extension=$2\n  handle_dependency_extensions "$formula" "$extension" &&'
assert s.count(needle)==1
s=s.replace(needle,'''  local extension=$2
  local direct dependency
  case "$formula@$version" in
    raphf@8.[67]|uploadprogress@8.[67])
      direct="$(brew deps --direct --include-build --include-test "$ext_tap/$formula@$version")" || return 1
      echo "$formula@$version: $direct" >> "$RUNNER_TEMP/declared-deps.txt"
      for dependency in $direct; do
        case "${dependency##*/}" in
          autoconf|pkgconf|php|php@"$version") ;;
          *) return 1 ;;
        esac
      done
      [ -n "$direct" ] || return 1
      local -a brew_opts=(-f --ignore-dependencies)
      ;;
  esac
  handle_dependency_extensions "$formula" "$extension" &&''')
p.write_text(s)
PY
/bin/bash -n .action/src/scripts/darwin.sh
git -C .action diff --stat
