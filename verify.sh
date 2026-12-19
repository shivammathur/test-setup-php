#!/usr/bin/env bash
set -euo pipefail
prefix=reports/$1
file=$(cat "$prefix.file")
asset=${file##*/}
digest=$(awk -v f="$asset" '$2==f {print $1}' archives.sha256)
test "${#digest}" -eq 64
variant=$(cat "$prefix.codec")
case "$variant" in
  direct|asyncstage|exchange)
    test ! -e "$file" ;;
  optimized)
    printf '%s  %s\n' "$digest" "$file" | sha256sum -c -
    ;;
esac
case "$variant" in
  optimized|direct|asyncstage|exchange)
    grep -E '^CURLSTATS 200 ' "$prefix.output" >"$prefix.curl"
    [[ "$(awk 'END {print $3}' "$prefix.curl")" == "$(awk -v f="$asset" '$2==f {print $1}' bytes.txt)" ]] ;;
esac
sha256sum /usr/bin/{php8.4,php-cgi8.4,phpdbg8.4,phpize8.4,php-config8.4} /usr/sbin/php-fpm8.4 \
  /usr/lib/php/20240924/{redis,mbstring,curl}.so >"$prefix.installed"
if [[ "$variant" = asyncstage || "$variant" = exchange ]]; then
  grep '^PLACEMENT ' "$prefix.output"
  [[ -z "$(sudo find / /run -maxdepth 1 -name '.php-ubuntu.*' -print -quit)" ]]
fi
if [[ "$1" != first ]]; then cmp reports/first.installed "$prefix.installed"; fi
grep -F 'sudo apt-get check' "$prefix.trace" >/dev/null
test ! -e /var/lib/dpkg/status-orig
test ! -e /usr/sbin/merge_status
php -r 'exit(PHP_MAJOR_VERSION === 8 && PHP_MINOR_VERSION === 4 && !PHP_ZTS ? 0 : 1);'
[[ "$(php-config --version)" = 8.4.* ]]
[[ "$(php-cgi -v)" = "PHP 8.4."* ]]
[[ "$(php-fpm -v)" = "PHP 8.4."* ]]
sudo /usr/sbin/php-fpm8.4 -t
systemctl is-active php8.4-fpm
sudo python3 - <<'PY'
import socket
with socket.socket(socket.AF_UNIX) as s:
    s.settimeout(3)
    s.connect('/run/php/php8.4-fpm.sock')
PY
sha256sum /var/lib/dpkg/status >"$prefix.status"
if [[ "$1" = first ]]; then
  php -v >reports/php.txt
  php -m >>reports/php.txt
  phpize -v >>reports/php.txt
  zstd --version >reports/codecs.txt
  pzstd --version >>reports/codecs.txt
  nproc >>reports/codecs.txt
else
  cmp reports/first.status "$prefix.status"
fi
