#!/usr/bin/env bash
set -euo pipefail
root=$(mktemp -d)
cleanup() {
  if [[ -n "${pid:-}" ]]; then kill "$pid" || true; fi
  rm -rf "$root"
}
trap cleanup EXIT
mkdir "$root/input" "$root/out"
dd if=/dev/urandom of="$root/input/payload" bs=1048576 count=4 status=none
tar -I zstd -cf "$root/image.zst" -C "$root/input" payload
node server.cjs "$root/image.zst" "$root/log" &
pid=$!
for _ in {1..100}; do
  [[ -s "$root/log.port" ]] && break
  sleep 0.05
done
base="http://127.0.0.1:$(cat "$root/log.port")"
# shellcheck disable=SC1090
source <(sed '/^install() {/,$d' stream.sh)
sudo() {
  local args=("$@")
  if [[ $1 = tar ]]; then
    [[ "${fail_tar:-no}" != yes ]] || return 2
    [[ "${args[8]}" = / ]] || exit 2
    args[8]="$root/out"
  fi
  command "${args[@]}"
}
for error in http-error truncated late-error corrupt; do
  rm -f "$root/out/payload"
  if stream "$base/$error"; then echo "Unexpected success $error"; exit 1; fi
  size=0
  if [[ -e "$root/out/payload" ]]; then size=$(wc -c <"$root/out/payload"); fi
  echo "$error failed, $size bytes persisted"
done
if fail_tar=yes stream "$base/ok"; then echo 'Ignored failed extraction'; exit 1; fi
stream "$base/http-error" "$base/truncated" "$base/late-error" "$base/corrupt" "$base/ok"
cmp "$root/input/payload" "$root/out/payload"
tail -5 "$root/log" | diff -u <(printf '/http-error\n/truncated\n/late-error\n/corrupt\n/ok\n') -
echo 'fallback verified'
