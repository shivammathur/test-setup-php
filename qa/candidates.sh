#!/usr/bin/env bash
set -eo pipefail
# Resolve every package used by the distro installer, with extension and tool dependencies.
versions=(5.6 7.0 7.1 7.2 7.3 7.4 8.0 8.1 8.2)
packages=()
for v in "${versions[@]}"; do
  mapfile -t group < <(sed "s/^/php$v-/" action/src/configs/php_packages)
  packages+=("${group[@]}" "php$v-redis" "php$v-sqlite3" "php$v-phalcon5")
done
packages+=(php-pear libgearman-dev libfbclient2 cmake ccache unixodbc-dev libev4 libevent-dev)
apt-cache policy "${packages[@]}" | awk '/^[^ ]/ {name=$1} /^  Candidate:/ {print "CANDIDATE",name,$2}' | sort
while read -r minor; do
  mapfile -t group < <(sed "s/^/php$minor-/" action/src/configs/php_packages)
  if apt-get -s --no-install-recommends install "${group[@]}" > /tmp/simulate.log 2>&1; then
    echo "PLAN $minor available"
  else
    tail -10 /tmp/simulate.log
    echo "PLAN $minor unavailable"
  fi
done < <(printf '%s\n' "${versions[@]}")
