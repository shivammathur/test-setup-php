#!/usr/bin/env bash
set -eo pipefail
fixture=$(mktemp -d)
pid=
trap 'if [[ -n "$pid" ]]; then kill "$pid"; fi; rm -rf "$fixture"' EXIT
mkdir -p "$fixture"/{root,input}/var/lib/dpkg "$fixture/input/usr/sbin"
echo original >"$fixture/root/var/lib/dpkg/status"
echo container >"$fixture/input/var/lib/dpkg/status"
echo partial >"$fixture/input/var/lib/dpkg/status-orig"
echo updates >"$fixture/input/var/lib/dpkg/status-diff"
echo 'raise SystemExit(1)' >"$fixture/input/usr/sbin/merge_status"
tar -I zstd -cf "$fixture/test.tar.zst" -C "$fixture/input" .
node server.cjs "$fixture/test.tar.zst" "$fixture/http" &
pid=$!
for _ in {1..80}; do
  [ -s "$fixture/http.port" ] && break
  sleep 0.1
done
base="http://127.0.0.1:$(cat "$fixture/http.port")"
# Exercise the installer functions in a temporary root.
# shellcheck disable=SC1090
source <(sed '/^export DEBIAN_FRONTEND/,$d' candidate.sh)
sudo() {
  case $1 in
    curl) command "$@" ;;
    rm) return 0 ;;
    tar)
      local -a args=("$@")
      [[ "${args[5]}" = -C && "${args[6]}" = / ]] || return 99
      args[6]="$fixture/root"
      command tar "${args[@]:1}"
      ;;
    cp|mv) command "$1" "$fixture/root$2" "$fixture/root$3" ;;
    LC_ALL=C.UTF-8) echo 'attempted' >"$fixture/merge"; python3 "$fixture/root$3" ;;
    *) return 99 ;;
  esac
}
tar_file=test.tar.zst
get "$fixture/download" "$base/http-error" "$base/empty" "$base/truncated" "$base/late-error" "$base/ok"
cmp "$fixture/download" "$fixture/$tar_file"
diff -u <(printf '/http-error\n/empty\n/truncated\n/late-error\n/ok\n') "$fixture/http"
if get "$fixture/download" "$base/http-error" "$base/late-error"; then exit 1; fi
export PHP_UBUNTU_ARCHIVE_DIR="$fixture"
if install; then exit 1; fi
test -s "$fixture/merge"
grep -Fx original "$fixture/root/var/lib/dpkg/status"
grep -Fx original "$fixture/root/var/lib/dpkg/status-orig"
grep -Fx updates "$fixture/root/var/lib/dpkg/status-diff"
rm "$fixture/merge"
echo invalid >"$fixture/$tar_file"
if install; then exit 1; fi
test ! -e "$fixture/merge"
grep -Fx original "$fixture/root/var/lib/dpkg/status"
echo 'HTTP failures, truncated transfers, extraction and merge failures verified.'
rm "$fixture/$tar_file"
if install; then exit 1; fi
export version=8.4
systemctl() {
  test "$1" = list-units
}
sudo() {
  echo "$*" >> "$fixture/service.log"
  [[ "$2" != start ]]
}
fix_service
diff -u <(printf 'systemctl start php8.4-fpm.service\nsystemctl daemon-reload\nsystemctl restart php8.4-fpm.service\n') "$fixture/service.log"
echo 'Missing local archive and recovery from initial service start failure verified.'
