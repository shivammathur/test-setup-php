#!/usr/bin/env bash
set -eo pipefail
. /etc/os-release
. action/src/scripts/unix.sh
. action/src/scripts/tools/ppa.sh
runner=github debug=release
package=php8.1-cli
work=$RUNNER_TEMP/cache-observations
snapshot() {
  local stage=$1
  local repo
  {
    dpkg-query -W "$package" php8.1-common
    php8.1 -r 'echo "PHP ", PHP_VERSION, ", PDO SQLite ", (new PDO("sqlite::memory:"))->query("select 42")->fetchColumn(), PHP_EOL;'
    apt-cache policy "$package"
    grep -El 'ondrej/php|setup-php-sury-mirrors|packages\.sury\.org/php|ppa\.setup-php\.com/sury' /etc/apt/sources.list.d/*.{sources,list} 2>/dev/null | sort -u || true
    if check_ppa ondrej/php; then echo "develop recognizes $check_lists_file"; else echo 'develop does not recognize a canonical Sury source'; fi
  } | tee "$work/$stage"
  { echo "### $stage"; echo '~~~'; cat "$work/$stage"; echo '~~~'; } >> "$GITHUB_STEP_SUMMARY"
}
if [[ $1 = prepare ]]; then
  mkdir -p "$work"
  if [[ $RUNNER_SOURCE = sury ]]; then
    add_ppa ondrej/php
    mapfile -t pkgs < <(dpkg-query -W -f='${db:Status-Abbrev} ${Package}\n' 'php8.1*' | awk '$1=="ii"{print $2}')
    sudo env DEBIAN_FRONTEND=noninteractive apt-get -yo Dpkg::Options::=--force-confold install "${pkgs[@]}"
  fi
  dpkg-query -W -f='${Version}' "$package" > "$work/before-version"
  snapshot before-restore
  exit 0
fi
snapshot after-restore
after=$(dpkg-query -W -f='${Version}' "$package")
before=$(cat "$work/before-version")
issues=()
if dpkg --compare-versions "$after" lt "$before"; then issues+=("Restore downgraded $package from $before to $after."); fi
sources='/etc/apt/sources.list.d'
if [[ $CACHE_SOURCE = sury ]]; then
  grep -F 'GET /php_8.1-nts+ubuntu22.04.tar.zst HTTP/1.1" 200' "$RUNNER_TEMP/http.log"
  [[ $after = *+debsuryorg* ]] || issues+=("Staged Sury revision did not install.")
  check_ppa ondrej/php || issues+=("Develop did not recognize the source in the Sury cache.")
fi
if [[ $RUNNER_SOURCE = sury ]] && grep -El 'ondrej/php' "$sources"/*.list "$sources"/*.sources 2>/dev/null | grep .; then
  issues+=("Restore reintroduced the Launchpad PPA on the migrated runner.")
fi
if [[ $RUNNER_SOURCE = launchpad && $CACHE_SOURCE = launchpad ]]; then
  if check_ppa ondrej/php; then issues+=("A Launchpad-only cache restore unexpectedly migrated the runner."); fi
fi
add_ppa ondrej/php
check_ppa ondrej/php
sudo apt-get -y -o Dpkg::Options::=--force-confold install php8.1-sqlite3
snapshot after-explicit-migration
count=$(grep -El 'ondrej/php|setup-php-sury-mirrors|packages\.sury\.org/php|ppa\.setup-php\.com/sury' "$sources"/*.{list,sources} 2>/dev/null | sort -u | wc -l || true)
[[ $count -eq 1 ]] || issues+=("Explicit migration left $count enabled PHP source files.")
if (( ${#issues[@]} )); then printf -- '- %s\n' "${issues[@]}" | tee -a "$GITHUB_STEP_SUMMARY"; exit 1; fi
