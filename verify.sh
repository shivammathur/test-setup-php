#!/usr/bin/env bash
set -euo pipefail
base=https://github.com/shivammathur/php-builder/releases
download() {
  curl -fsSL --retry 3 --connect-timeout 10 --max-time 90 "$1" -o "$2"
}
download "$base/download/$SERIES/install.sh" named.sh
download "$base/latest/download/install.sh" latest.sh
cmp named.sh latest.sh
sha256sum named.sh
download "$base/download/$SERIES/php$SERIES.manifest" published
read -ra args <<< "$VARIANT"
suffix=''
if [[ $VARIANT = *zts* ]]; then suffix=-zts; fi
if [[ $VARIANT = *asan* ]]; then suffix+=-asan; fi
read -r patch commit < <(awk -v key="$SERIES$suffix+ubuntu26.04" '$1==key {print $2, $3}' published)
if [[ $VARIANT = *debug* ]]; then suffix+=-dbgsym; fi
expected="$patch$suffix${commit:+ $commit}"
manifest="/etc/php/$SERIES/.php-builder-manifest"
if [[ -x /usr/bin/php$SERIES ]]; then
  for t in php php-config; do update-alternatives --set "$t" "/usr/bin/$t$SERIES"; done
fi
for pass in named latest; do
  BASH_XTRACEFD=4 bash -x "$pass.sh" self-hosted "$SERIES" "${args[@]}" 4>"/tmp/$pass.trace" >"/tmp/$pass.log" 2>&1 || {
    tail -20 "/tmp/$pass.log"; tail -12 "/tmp/$pass.trace"; exit 1;
  }
  grep -Fx "$expected" "$manifest" || { cat "$manifest"; tail -20 "/tmp/$pass.trace"; exit 1; }
  if [[ $pass = named ]]; then
    if [[ $patch = *-[0-9]* || $VARIANT != nts || $SERIES = 8.7 ]]; then
      grep '^+ extract_build ' /tmp/named.trace
    else
      grep '^+ check_php_manifest ' /tmp/named.trace
    fi
    sha256sum "/usr/bin/php$SERIES" > /tmp/initial.sha
  else
    grep '^+ check_php_manifest ' /tmp/latest.trace
    if grep -E '^\++ (get -q |extract_build |setup_php_deps|record_php_manifest|.*apt-get )' /tmp/latest.trace; then exit 1; fi
    sha256sum -c /tmp/initial.sha
  fi
  php -n -r 'echo PHP_VERSION, PHP_ZTS ? " zts" : " nts", PHP_EOL; if (PHP_MAJOR_VERSION . "." . PHP_MINOR_VERSION !== getenv("SERIES")) exit(1);'
done
