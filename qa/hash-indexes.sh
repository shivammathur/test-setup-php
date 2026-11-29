#!/usr/bin/env bash
set -eo pipefail
for directory in "$@"; do
  for index in "$directory"/Packages*; do
    for algorithm in 256 512; do
      read -r digest _ < <("sha${algorithm}sum" "$index")
      mkdir -p "$directory/by-hash/SHA$algorithm"
      cp "$index" "$directory/by-hash/SHA$algorithm/$digest"
    done
  done
done
