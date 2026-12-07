#!/usr/bin/env bash
set -eo pipefail
. /etc/os-release
version=$PHP_SERIES
sudo_dir=/etc/apt/sources.list.d
case $1 in
  seed)
    case $SEED in
      php-ubuntu|php-builder)
        curl -fLsS --retry 2 "https://github.com/shivammathur/$SEED/releases/latest/download/install.sh" -o "$RUNNER_TEMP/producer.sh"
        if [[ $SEED == php-ubuntu ]]; then bash "$RUNNER_TEMP/producer.sh" "$version" release nts
        else bash "$RUNNER_TEMP/producer.sh" "$MODE" "$version" release nts; fi ;;
      launchpad|old-mirror)
        # Use 2.40.0's writer to reproduce the installed layout, even when the historical service is offline.
        . previous/src/scripts/unix.sh
        . previous/src/scripts/tools/ppa.sh
        if [[ $SEED == launchpad ]]; then
          ppa=ondrej/php; uri="https://ppa.launchpadcontent.net/ondrej/php/ubuntu"
        else
          ppa=sp/php; uri="https://ppa.setup-php.com/ondrej/php/ubuntu"
        fi
        key="$key_dir/${ppa/\//-}-keyring.gpg"
        if [[ ! -s "$key" ]]; then
          gpg --dearmor <launchpad-php.asc | sudo tee "$key" >/dev/null
        fi
        write_list "$(get_sources_format)" "$ppa" "$uri" "$VERSION_CODENAME" main "$key" ;;
      migrated-cache)
        bash "$0" add ;;
    esac ;;
  add)
    . candidate/src/scripts/unix.sh
    . candidate/src/scripts/tools/ppa.sh
    runner=$MODE debug=release add_ppa ondrej/php ;;
  snapshot)
    stage=$2
    php_ver=$(php -r 'echo PHP_VERSION;' 2>/dev/null || echo absent)
    printf '### %s\n\nPHP %s\n\n' "$stage" "$php_ver" | tee -a "$GITHUB_STEP_SUMMARY"
    files=$(sudo find "$sudo_dir" -maxdepth 1 \( -name '*.sources' -o -name '*.list' \) -type f -exec grep -El '(ondrej/php|packages\.sury\.org/php|ppa\.setup-php\.com/(sury|ondrej/php))' {} + | sort || true)
    printf '%s\n' "${files:-No PHP source}" | tee -a "$GITHUB_STEP_SUMMARY"
    for file in $files; do
      sudo grep -E '^(deb |URIs:|Suites:|Components:|Signed-By:)' "$file" | head -8 || true
    done
    if [[ $stage == 'After action' ]]; then
      php -r 'if (PHP_MAJOR_VERSION.".".PHP_MINOR_VERSION !== getenv("PHP_SERIES") || !extension_loaded("mbstring")) exit(1);'
    fi ;;
  packages)
    file="$sudo_dir/php.sources"; [[ -s "$file" ]] || file="$sudo_dir/php.list"
    test -s "$file"
    grep -Fq '/usr/share/keyrings/debsuryorg-archive-keyring.gpg' "$file"
    if sudo grep -El '(ppa\.launchpad(content)?\.net/ondrej/php|ppa\.setup-php\.com/ondrej/php)' "$sudo_dir"/*.list "$sudo_dir"/*.sources 2>/dev/null | grep .; then exit 1; fi
    mkdir -p "$RUNNER_TEMP/ppa-package"
    cd "$RUNNER_TEMP/ppa-package"
    opts=(-o "Dir::Etc::sourcelist=$file" -o Dir::Etc::sourceparts=- -o Dir::State::status=/dev/null)
    apt-get "${opts[@]}" download "php$version-sqlite3"
    dpkg-deb -f ./*.deb Package Version Architecture | tee -a "$GITHUB_STEP_SUMMARY" ;;
esac
