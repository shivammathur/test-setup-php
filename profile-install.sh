#!/usr/bin/env bash
# Usage: bash profile-install.sh /tmp/profile install.sh 8.4 release nts
set -eu
prefix=$1
shift
export PS4='+${EPOCHREALTIME} ${FUNCNAME[0]:-main}:${LINENO}: '
exec 4>"$prefix.trace"
export BASH_XTRACEFD=4
start=$EPOCHREALTIME
if bash -x "$@" >"$prefix.output" 2>&1; then
  finish=$EPOCHREALTIME
  printf '%s %s\n' "$start" "$finish" >"$prefix.time"
else
  tail -30 "$prefix.output"
  exit 1
fi
python3 "$(dirname "$0")/profile_install.py" "$prefix"
