#!/usr/bin/env bash
set -eu
cd "$GITHUB_WORKSPACE"
prefix=reports/$1
script=$2.sh
shift 2
printf '%s\n' "$script $*" > "$prefix.args"
export PS4='+${EPOCHREALTIME} ${FUNCNAME[0]:-main}:${LINENO}: '
if /usr/bin/time -f '%e' -o "$prefix.seconds" bash -x "$script" "$@" > "$prefix.log" 2>&1; then
  touch "$prefix.ok"
else
  tail -60 "$prefix.log"
  exit 1
fi
