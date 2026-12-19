#!/usr/bin/env bash
set -euo pipefail
cd "$GITHUB_WORKSPACE"
export requests="$GITHUB_WORKSPACE/reports/real-mirrors"
: >"$requests"
# Refuse the first N endpoints, then leave the actual curl-to-tar pipe intact.
curl() {
  printf '%s\n' "$2" >>"$requests"
  if [[ $(wc -l <"$requests") -le "$TRIAL" ]]; then return 22; fi
  command curl "$@"
}
export -f curl
bash time.sh mirror candidate "$PHP_VERSION" "$BUILD" "$THREADS"
cat "$requests"
[[ $(wc -l <"$requests") -eq $((TRIAL+1)) ]]
hosts=(github.com artifacts.php-ubuntu.setup-php.com artifacts.setup-php.com dl.cloudsmith.io)
for ((n=0;n<=TRIAL;n++)); do
  [[ "$(sed -n "$((n+1))p" "$requests")" = "https://${hosts[n]}/"* ]]
done
bash validate.sh fpm
bash validate.sh check_status mirror
file=$(awk '{print $2}' reports/archive.sha256)
for binary in /usr/bin/php8.4 /usr/sbin/php-fpm8.4; do
  tar -I zstd -xOf "$file" ".$binary" | cmp - "$binary"
done
php -r 'exit(PHP_MAJOR_VERSION === 8 && PHP_MINOR_VERSION === 4 ? 0 : 1);'
bash validate.sh packages
