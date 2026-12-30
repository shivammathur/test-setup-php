#!/usr/bin/env bash
profile_event() { printf '%s\n' "$*" >&9; }
if [[ "$0" = /tmp/install.sh ]]; then
  profile_event bootstrap
  curl() {
    local rc=0 origin=github
    [[ "$*" != *artifacts.php-darwin* ]] || origin=mirror
    profile_event fetch "$origin"
    command curl "$@" -w '%{http_code}%{stderr}NET %{http_code} %{size_download} %{time_starttransfer} %{time_total}\n' || rc=$?
    profile_event fetched "$rc"
    return "$rc"
  }
  tar() {
    if [[ "$1" = --version ]]; then profile_event hashed; fi
    command tar "$@"
  }
elif [[ "$0" = */php-darwin-bootstrap.*/install.sh ]]; then
  profile_event controller
  mktemp() {
    if [[ "$*" = *php-darwin-archive-members* ]]; then profile_event extract; fi
    command mktemp "$@"
  }
  tar() {
    local rc=0 label="${kegs:-base}"
    if [[ "$1" = --version ]]; then command tar "$@"; return $?; fi
    if [[ "$FUNCNAME" = tar && "${FUNCNAME[1]}" = extract_base ]]; then label=base; fi
    label=${label%% *}
    profile_event unpack "$label"
    command tar "$@" || rc=$?
    profile_event unpacked "$label" "$rc"
    return "$rc"
  }
  mv() {
    if [[ "${PHP_DARWIN_PHASE:-}" = homebrew.tap ]]; then profile_event tap; fi
    command mv "$@"
  }
  cmp() {
    if [[ "${PHP_DARWIN_PHASE:-}" = homebrew.receipts ]]; then profile_event receipts; fi
    command cmp "$@"
  }
  rm() {
    if [[ "${PHP_DARWIN_PHASE:-}" = cleanup && "${1:-}" = -rf ]]; then profile_event cleanup; fi
    command rm "$@"
  }
fi
