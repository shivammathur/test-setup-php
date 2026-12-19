#!/usr/bin/env bash
set -euo pipefail
count=$(wc -l <reports/order)
for ((i=1; i<count; i++)); do
  sudo systemctl stop php8.4-fpm
  bash time.sh "$i" 8.4 "$BUILD" nts
  bash verify.sh "$i"
done
