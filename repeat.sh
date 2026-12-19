#!/usr/bin/env bash
set -euo pipefail
for i in 1 2 3 4 5 6 7 8; do
  sudo systemctl stop php8.4-fpm
  bash time.sh "$i" 8.4 "$BUILD" nts
  bash verify.sh "$i"
done
