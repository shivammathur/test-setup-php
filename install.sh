#!/usr/bin/env bash
# Test-only macOS profiler. Run on a disposable Mac with Homebrew:
#   bash install.sh 8.1 [release] [nts] [local_archive] [extensions]
# Or set BASH_ENV to this script for the setup-php step (see the test workflow).
# Only temporary copies of pinned, published installers are instrumented.
if [ -z "${PHP_PROFILE_ROOT:-}" ]; then
  PHP_PROFILE_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)" || exit 1
  export PHP_PROFILE_ROOT
fi

profile_begin() {
  export PHP_PROFILE_DIR
  PHP_PROFILE_DIR=$(mktemp -d "${RUNNER_TEMP:-/tmp}/php-profile.XXXXXX") || return 1
  # One monotonic clock for the parent and its workers. A marker is one small
  # write, with no process launch or timestamp command at the measurement site.
  exec 9> >(/usr/bin/perl -MTime::HiRes=clock_gettime,CLOCK_MONOTONIC -ne '
    BEGIN {$|=1} printf "%.9f\t%s", clock_gettime(CLOCK_MONOTONIC), $_
  ' > "$PHP_PROFILE_DIR/events.tsv")
}
profile_phase() { printf 'phase\t%s\n' "$1" >&9; }
profile_job() { printf '%s\t%s\n' "$1" "$2" >&9; }

profile_copy() {
  profile_phase "instrument.$1"
  /usr/bin/perl "$PHP_PROFILE_ROOT/mark.pl" "$1" "$2" "$PHP_PROFILE_ROOT/pins.tsv" > "$PHP_PROFILE_DIR/$1.sh" || {
    echo 'Unexpected release or profile marker. Stopping before execution.' >&2
    return 1
  }
}
profile_transfer() {
  local kind=$1 result=0
  shift
  command "$@" -w "%{http_code}%{stderr}PROFILE $kind %{response_code} %{size_download} %{time_namelookup} %{time_connect} %{time_appconnect} %{time_redirect} %{time_starttransfer} %{time_total} %{num_redirects}\n" 2>> "$PHP_PROFILE_DIR/http.log" || result=$?
  return "$result"
}
profile_install() {
  local original=$1 rc=0
  shift
  printf '%s\n' "$PHP_PROFILE_DIR" > "${RUNNER_TEMP:-/tmp}/php-profile-${PROFILE_CASE:-standalone}.path"
  profile_phase bootstrap.prepare
  cp "$original" "$PHP_PROFILE_DIR/original.sh" || return 1
  profile_copy bootstrap "$PHP_PROFILE_DIR/original.sh" || return 1
  profile_phase bootstrap.start
  PHP_PROFILE_STAGE=bootstrap command bash "$PHP_PROFILE_DIR/bootstrap.sh" "$@" > "$PHP_PROFILE_DIR/install.log" 2>&1 || rc=$?
  profile_phase "done"
  if [ "$rc" != 0 ]; then cat "$PHP_PROFILE_DIR/install.log" >&2; fi
  return "$rc"
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  [ "$(uname -s)" = Darwin ] || exit 1
  export BASH_ENV="$PHP_PROFILE_ROOT/install.sh"
  version=${1:?Pass a PHP minor such as 8.1}
  [[ "$version" =~ ^[578]\.[0-9]$ ]] || exit 1
  profile_begin || exit 1
  printf 'Profile output in %s\n' "$PHP_PROFILE_DIR"
  if [ -z "${PROFILE_BOOTSTRAP:-}" ]; then
    profile_phase bootstrap.download
    PROFILE_BOOTSTRAP="$PHP_PROFILE_DIR/release.sh"
    profile_transfer bootstrap curl -fsSL --max-time 90 -o "$PROFILE_BOOTSTRAP" \
      "https://github.com/shivammathur/php-darwin/releases/download/php-$version/install.sh" >/dev/null || exit 1
  fi
  profile_install "$PROFILE_BOOTSTRAP" "$@" || exit 1
  exec 9>&-
  cat "$PHP_PROFILE_DIR/install.log"
  exec python3 "$PHP_PROFILE_ROOT/report.py" "$PHP_PROFILE_DIR"
fi

# macOS Bash 3.2 sources BASH_ENV before setting $0 to the input script.
if [ -z "${PHP_PROFILE_STAGE:-}" ]; then
  if [ -z "${PHP_PROFILE_DIR:-}" ]; then profile_begin || exit 1; fi
  sudo() {
    if [[ "$1" == curl && " $* " == *' -o /tmp/install.sh '* && "$*" == *php-darwin* ]]; then
      profile_phase bootstrap.download
      profile_transfer bootstrap sudo "$@"
    else
      command sudo "$@"
    fi
  }
  bash() {
    if [ "${repo:-}" = php-darwin ] && [ "${1:-}" = /tmp/install.sh ]; then
      profile_install "$@" || exit 1
    else
      command bash "$@"
    fi
  }
  brew() {
    case "${1:-}" in install|upgrade|reinstall) exit 1 ;; esac
    command brew "$@"
  }
elif [ "$PHP_PROFILE_STAGE" = bootstrap ]; then
  curl() {
    if [[ "$*" == *php-darwin-bootstrap.*/php_*.tar.zst* ]]; then
      local result=0
      profile_phase archive.download
      profile_transfer archive curl "$@" || result=$?
      profile_phase archive.response
      return "$result"
    fi
    command curl "$@"
  }
  bash() {
    if [[ "${1:-}" == */php-darwin-bootstrap.*/install.sh ]]; then
      # The original bootstrap already authenticated the selected archive.
      # Keep the original controller and verify its release digest again.
      local rc=0
      profile_copy controller "$1" || return 1
      shift
      profile_phase controller.start
      PHP_PROFILE_STAGE=controller command bash "$PHP_PROFILE_DIR/controller.sh" "$@" || rc=$?
      return "$rc"
    fi
    command bash "$@"
  }
elif [ "$PHP_PROFILE_STAGE" = controller ]; then
  tar() {
    if [[ " $* " == *" -xkmpf "* ]]; then
      local label=base rc=0
      case " $* " in *' Cellar/aspell/'*) label=aspell ;; *' Cellar/icu4c'*) label=icu ;; esac
      profile_job begin "$label"
      command tar "$@" || rc=$?
      profile_job end "$label"
      return "$rc"
    fi
    command tar "$@"
  }
fi

# Timed subcommands can run in background workers. They are separate spans.
profile_subcommand() {
  local name=$1 rc=0
  shift
  profile_job begin "$name"
  "$@" || rc=$?
  profile_job end "$name"
  printf '%s %s\n' "$name" "$rc" >> "$PHP_PROFILE_DIR/commands.log"
  return "$rc"
}
