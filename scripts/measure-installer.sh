#!/usr/bin/env bash
# Observe the actual response without adding a request or altering curl's output.
curl() {
  local arg destination='' range=full next='' status=0
  for arg in "$@"; do
    case "$next" in -o) destination=$arg;; --range) range=$arg;; esac
    next=$arg
  done
  command curl "$@" || status=$?
  if [[ "$destination" == */php-darwin-bootstrap.*/php_*.tar.zst ]] && [ -s "$destination" ]; then
    printf '%s\t%s\t%s\t%s\n' "$INSTALL_PHASE" "$range" "$(wc -c < "$destination" | tr -d ' ')" "$status" >> "$RUNNER_TEMP/requests.tsv"
  fi
  return "$status"
}

bash() {
  local started ended log status=0
  if [ "${repo:-}" != php-darwin ] || [ "${1:-}" != /tmp/install.sh ]; then
    command bash "$@"
    return $?
  fi
  if [ -n "${PHP_DARWIN_TEST_INSTALLER:-}" ]; then
    shift
    set -- "$PHP_DARWIN_TEST_INSTALLER" "$@"
  fi
  cmp "$1" "$RUNNER_TEMP/verified/install.sh" || exit 1
  started=$(python3 -c 'import time; print(time.monotonic_ns())')
  log="${RUNNER_TEMP:?}/php-darwin-setup-install-${INSTALL_PHASE:?}.log"
  command bash "$@" > "$log" 2>&1 || status=$?
  ended=$(python3 -c 'import time; print(time.monotonic_ns())')
  echo "$INSTALL_PHASE $(( (ended - started) / 1000000 )) ms status=$status" >> "$RUNNER_TEMP/install-timings.txt"
  cat "$log"
  if [ "$status" -ne 0 ]; then exit "$status"; fi
  # Stop here before a missing optional module can cause a source fallback.
  if [ "$PHP_DARWIN_REQUIRE_PACKS" = true ]; then
    php -r 'foreach (explode(",",getenv("CACHE_EXTENSIONS")) as $ext) if (!extension_loaded(trim($ext))) exit(1);' || exit 1
  fi
  return 0
}

function /usr/bin/curl() {
  if [[ "$*" == *file:///dev/fd/0* ]]; then
    [[ "$*" == '-q --proto =file -fsS --range '* ]] || return 1
    printf '%s %s\n' "$INSTALL_PHASE" "$6" >> "$RUNNER_TEMP/ranges.tsv"
  fi
  command /usr/bin/curl "$@"
}

# Observe the unmodified controller's trust helper on both Homebrew layouts.
observe_ruby() {
  local binary=$1 status=0
  shift
  command "$binary" "$@" || status=$?
  case "${1:-} ${2:-} ${3:-}" in
    '--disable=gems - snapshot'|'--disable=gems - add'|'--disable=gems - remove')
      printf '%s\t%s\t%s\n' "$INSTALL_PHASE" "$3" "$status" >> "$RUNNER_TEMP/trust.tsv" ;;
  esac
  return "$status"
}

function /usr/bin/ruby() { observe_ruby /usr/bin/ruby "$@"; }
function /opt/homebrew/Library/Homebrew/vendor/portable-ruby/current/bin/ruby() {
  observe_ruby /opt/homebrew/Library/Homebrew/vendor/portable-ruby/current/bin/ruby "$@"
}
function /usr/local/Homebrew/Library/Homebrew/vendor/portable-ruby/current/bin/ruby() {
  observe_ruby /usr/local/Homebrew/Library/Homebrew/vendor/portable-ruby/current/bin/ruby "$@"
}
