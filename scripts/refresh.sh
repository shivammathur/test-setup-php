#!/usr/bin/env bash
set -eo pipefail
export LC_ALL=C
# shellcheck source=/dev/null
. /etc/os-release
# shellcheck source=/dev/null
. setup-php/src/scripts/tools/ppa.sh
# Keep the runner's indexes intact and force a cold refresh using the real helper.
root=$(mktemp -d /tmp/setup-php-refresh.XXXXXXXX)
chmod 755 "$root"
mkdir "$root/lists" "$root/cache"
config=/etc/apt/apt.conf.d/99setup-php-benchmark
trap 'sudo rm "$config"' EXIT
printf 'Dir::State::lists "%s/lists";\nDir::Cache "%s/cache";\n' "$root" "$root" | sudo tee "$config"
before=$(wc -l < /var/log/setup-php-updates)
start=$(date +%s%N)
update_lists '' '' '' '' --force
elapsed=$(( ($(date +%s%N) - start) / 1000000 ))
[[ $(wc -l < /var/log/setup-php-updates) == "$((before+1))" ]]
echo "FORCED_UPDATE_MS=$elapsed"
sudo apt-get -y --no-install-recommends install hello
hello --version
sudo apt-get check
php -v
