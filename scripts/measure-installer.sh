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
  shasum -a 256 "$(command -v php)" "$(command -v php-config)" > "$RUNNER_TEMP/runtime.sha"
  cat "$file.log"
  if [ "$status" -ne 0 ]; then exit "$status"; fi
  if [ "$PHP_DARWIN_REQUIRE_PACKS" = true ]; then
    php -r 'foreach (explode(",",getenv("CACHE_EXTENSIONS")) as $ext) if (!extension_loaded(trim($ext))) exit(1);' || exit 1
  fi
  return 0
}

# Copy only setup-php's existing brew watchdog streams, keeping brew resolution intact.
tee() {
  case "${1:-}" in
    */setup-php-brew.*/stdout.log|*/setup-php-brew.*/stderr.log)
      command tee -a "$1" "$RUNNER_TEMP/tap-output.log" ;;
    *) command tee "$@" ;;
  esac
}
