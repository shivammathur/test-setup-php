#!/usr/bin/env bash
# setup-php's run_script passes its downloaded installer to Bash.
bash() {
  if [ "${repo:-}" != php-darwin ] || [ "${1:-}" != /tmp/install.sh ]; then
    command bash "$@"
    return $?
  fi
  local TIMEFORMAT='%3R' status=0 file="${RUNNER_TEMP:?}/php-darwin-install-${INSTALL_PHASE:?}"
  cp "$1" "$file.sh" || exit 1
  { time command bash "$@" >"$file.log" 2>&1; } 2>"$file.time" || status=$?
  cat "$file.log"
  if [ "$status" -ne 0 ]; then exit "$status"; fi
  if [ "$PHP_DARWIN_REQUIRE_PACKS" = true ]; then
    php -r 'foreach (explode(",",getenv("CACHE_EXTENSIONS")) as $ext) if (!extension_loaded(trim($ext))) exit(1);' || exit 1
  fi
  return 0
}
