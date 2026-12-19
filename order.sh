#!/usr/bin/env bash
# Force repair and merge failure with slow mock service startup. No system changes.
set -eu
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
export out
systemctl() { true; }
sudo() {
  case "$1" in
    curl) printf 200 ;;
    tar) if [[ $scenario == extract-failure ]]; then return 2; fi ;;
    LC_ALL=*) if [[ $scenario == merge-failure ]]; then return 2; fi ;;
    mv) touch "$out/merged" ;;
    systemctl) sleep 0.2; touch "$out/service" ;;
    apt-get)
      test -e "$out/merged" || touch "$out/early"
      touch "$out/checked"
      if [[ $scenario == repair ]]; then return 1; fi ;;
    apt)
      test -e "$out/service" || touch "$out/early"
      touch "$out/repair" ;;
    tee)
      test -e "$out/service" || touch "$out/early"
      touch "$out/redis" ;;
  esac
  return 0
}
export -f systemctl sudo
for scenario in normal repair merge-failure extract-failure; do
  export scenario
  rm -f "${out:?}"/*
  rc=0
  bash candidate.sh 8.4 release nts || rc=$?
  test ! -e "$out/early"
  case $scenario in
    normal|repair)
      [[ $rc = 0 && -e "$out/service" && -e "$out/checked" && -e "$out/redis" ]]
      if [[ $scenario = repair ]]; then test -e "$out/repair"; else test ! -e "$out/repair"; fi ;;
    merge-failure)
      [[ $rc != 0 && -e "$out/service" && ! -e "$out/checked" && ! -e "$out/redis" ]] ;;
    extract-failure)
      [[ $rc != 0 && ! -e "$out/service" && ! -e "$out/merged" && ! -e "$out/checked" ]] ;;
  esac
  echo "passed $scenario"
done
