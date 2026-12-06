#!/usr/bin/env bash
# Each independent check leaves a status even when another check fails.
set -eu
name=$1
shift
mkdir -p results
echo "::group::$name"
if "$@" >"results/$name.log" 2>&1; then
  rc=0
else
  rc=$?
  tail -60 "results/$name.log"
fi
echo "::endgroup::"
printf '%s\t%s\n' "$name" "$rc" | tee -a results/checks.tsv
