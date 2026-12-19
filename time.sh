#!/usr/bin/env bash
set -eu
cd "$GITHUB_WORKSPACE"
prefix=reports/$1
script=$2.sh
shift 2
printf '%s\n' "$script $*" > "$prefix.args"
cp /var/lib/dpkg/status "$RUNNER_TEMP/status-orig"
export PS4='+${EPOCHREALTIME} ${FUNCNAME[0]:-main}:${LINENO}: '
exec 4>"$prefix.log"
export BASH_XTRACEFD=4
if /usr/bin/time -f '%e' -o "$prefix.seconds" bash -x "$script" "$@" > "$prefix.output" 2>&1; then
  touch "$prefix.ok"
else
  tail -60 "$prefix.log"
  exit 1
fi
