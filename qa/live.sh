#!/usr/bin/env bash
set -euo pipefail
. /etc/os-release
python3 qa/key_trace.py "$ROUTE" /var/tmp/sury-key-qa/requests.tsv
mapfile -t origins < <(apt-get indextargets --no-release-info --format '$(REPO_URI)' "Release: $VERSION_CODENAME" 'Identifier: Packages' | grep -E 'ondrej/php/ubuntu|packages\.sury\.org/php|ppa\.setup-php\.com/sury|setup-php-sury-mirrors' | sort -u)
test "${#origins[@]}" = 1
origin=${origins[0]%/}
if [[ "$ROUTE" != primary ]]; then test "$origin" = https://ppa.setup-php.com/sury; fi
case "$origin" in https://packages.sury.org/php|https://ppa.setup-php.com/sury) ;; *) exit 1 ;; esac
shopt -s nullglob
managed=(/etc/apt/sources.list.d/setup-php-ubuntu-sury-*)
test "${#managed[@]}" = 1
grep -F "$origin/" "${managed[0]}"
case "$origin" in
  https://ppa.setup-php.com/sury)
    grep -Eq '^By-Hash: force$| by-hash=force( |])' "${managed[0]}"
    grep -Fq 'https://packages.sury.org/php/'  /var/tmp/qa-sury-updates
    grep -Fq 'https://ppa.setup-php.com/sury/' /var/tmp/qa-sury-updates ;;
  *) if grep -Eq '^By-Hash: force$| by-hash=force( |])' "${managed[0]}"; then exit 1; fi
     if grep -Fq 'https://ppa.setup-php.com/sury/' /var/tmp/qa-sury-updates; then exit 1; fi ;;
esac
cd "$RUNNER_TEMP"
opts=(-o "Dir::Etc::sourcelist=${managed[0]}" -o Dir::Etc::sourceparts=- -o Dir::State::status=/dev/null -o Dir::Cache::pkgcache= -o Dir::Cache::srcpkgcache=)
apt-get "${opts[@]}" download php8.2-cli | tee fetched
grep -F " $origin " fetched
dpkg-deb -f php8.2-cli_*.deb Package | grep -Fx php8.2-cli
php -r 'if (PHP_MAJOR_VERSION !== 8 || PHP_MINOR_VERSION !== 2 || !extension_loaded("redis")) exit(1);'
echo "$VERSION_ID $ROUTE selected $origin; downloaded php8.2-cli and loaded Redis." | tee -a "$GITHUB_STEP_SUMMARY"
