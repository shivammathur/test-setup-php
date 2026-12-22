#!/usr/bin/env bash
set -euo pipefail
trap 'tail -32 /tmp/php-verify.trace' ERR
# Only redirect the download to the exact staged PHP archive.
# shellcheck disable=SC2016
sed -i 's@/download/$version/$tar_file@/download/$version/repack-manifest-$tar_file@' install.sh
manifest=/etc/php/8.4/.php-builder-manifest
suffix=
if [[ $BUILD = zts ]]; then suffix=-zts; fi
if [[ $FLAVOR = debug ]]; then suffix+=-dbgsym; fi
if [[ $FLAVOR = asan ]]; then suffix+=-asan; fi
run_install() {
  BASH_XTRACEFD=4 bash -x install.sh self-hosted 8.4 "$BUILD" "$FLAVOR" 4>/tmp/php-verify.trace >/tmp/output 2>&1 || { tail -30 /tmp/output; return 1; }
}
run_install
grep -Fq '+ extract_build php_8.4' /tmp/php-verify.trace
sha=$(sha256sum /usr/bin/php8.4)
[[ $(<"$manifest") = "8.4.29$suffix ${sha%% *}" ]]
[[ $(php-config --version) = 8.4.29 ]]
[[ $(php -n -r 'echo PHP_VERSION,PHP_ZTS?" zts":" nts";') = "8.4.29 $BUILD" ]]
if [[ $FLAVOR = debug ]]; then
  id=$(readelf -n /usr/bin/php8.4 | awk '/Build ID:/ {print $3}')
  [[ -s /usr/lib/debug/.build-id/${id:0:2}/${id:2}.debug ]]
fi
before=$(stat -c '%i %z' /usr/bin/php8.4 "$manifest")
time run_install
grep -Fq '+ check_php_manifest' /tmp/php-verify.trace
if grep -Eq '^\++ (.*apt-get |get -q |extract_build |switch_version|configure$)' /tmp/php-verify.trace; then exit 1; fi
[[ $(stat -c '%i %z' /usr/bin/php8.4 "$manifest") = "$before" ]]
# Restore an older timestamp after changing the CLI and verify rejection.
sudo cp -p /usr/bin/php8.4 /tmp/php.original
printf x | sudo tee -a /usr/bin/php8.4 >/dev/null
sudo touch -r /tmp/php.original /usr/bin/php8.4
export version=8.4
export php_release=8.4.29
export PHP_PKG_SUFFIX=$suffix
eval "$(sed -n '/^check_php_manifest() {/,/^}/p' install.sh)"
if check_php_manifest; then exit 1; fi
sudo cp -p /tmp/php.original /usr/bin/php8.4
check_php_manifest
echo "Verified $(cat "$manifest")"
