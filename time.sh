#!/usr/bin/env bash
set -eu
cd "$GITHUB_WORKSPACE"
prefix=reports/$1
script=$2.sh
shift 2
printf '%s\n' "$script $*" > "$prefix.args"
cp /var/lib/dpkg/status "$RUNNER_TEMP/status-orig"
bash profile-install.sh "$prefix" "$script" "$@"
touch "$prefix.ok"
