#!/usr/bin/env bash
set -eo pipefail
export BENCH_ROOT="$RUNNER_TEMP/ppa-bench"
mkdir -p "$BENCH_ROOT/snapshot" results
# Remove runner-provided PHP repositories. Keep the runner's ordinary distro indexes.
for source in /etc/apt/sources.list.d/*; do
  if [[ -f "$source" ]] && grep -Eq '(launchpad(content)?\.net|setup-php\.com)/ondrej/php/ubuntu|packages\.sury\.org/php|ppa\.setup-php\.com/sury|setup-php-sury-mirrors' "$source"; then
    sudo rm "$source"
  fi
done
sudo find /var/lib/apt/lists -type f \( -name '*sury*' -o -name '*ondrej*' \) -delete
sudo cp -a --reflink=auto /var/lib/apt/lists /etc/apt/sources.list.d "$BENCH_ROOT/snapshot"
sudo install -m 755 bench/apt-get /usr/local/sbin/apt-get
test "$(sudo sh -c 'command -v apt-get')" = /usr/local/sbin/apt-get
printf 'os\tpair\tbranch\toperation\tms\trc\torigin\tphp_index\tapt_updates\tapt_errors\tapt_targets\n' >results/timings.tsv
reset_lists() {
  sudo rsync -a --delete "$BENCH_ROOT/snapshot/lists/" /var/lib/apt/lists/
  sudo rm -f /tmp/os_lists*
}
export -f reset_lists
order=(main develop)
if (( PAIR % 2 == 0 )); then order=(develop main); fi
for revision in "${order[@]}"; do
  sudo rsync -a --delete "$BENCH_ROOT/snapshot/sources.list.d/" /etc/apt/sources.list.d/
  reset_lists
  sudo rm -f /usr/share/keyrings/{sury-php,ondrej-php,sp-php,debsuryorg-archive}-keyring.gpg /tmp/os-release
  bash bench/time-functions.sh "$revision"
done
cat results/timings.tsv
