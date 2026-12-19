#!/usr/bin/env bash
set -euo pipefail
root=$(mktemp -d)
dest=$root/output
input=$root/input
cleanup() {
  if [[ -n "${pid:-}" ]]; then kill "$pid" || true; fi
  rm -rf "$root"
}
trap cleanup EXIT
mkdir -p "$input/bin" "$input/new" "$input/var/lib/dpkg" "$root/seed/var/lib/dpkg" "$root/seed/var/lib/apt/lists" "$root/seed/bin"
printf 'installed\n' >"$root/seed/bin/existing"
printf 'retain me\n' >"$root/seed/bin/keep"
printf 'original\n' >"$root/seed/var/lib/dpkg/status"
printf 'metadata\n' >"$root/seed/var/lib/apt/lists/ondrej-old"
printf 'updated\n' >"$input/bin/existing"
chmod 751 "$input/bin/existing"
ln "$input/bin/existing" "$input/bin/hard"
ln -s existing "$input/bin/link"
printf 'ignore this\n' >"$input/var/lib/dpkg/status"
dd if=/dev/urandom of="$input/new/payload" bs=1048576 count=4 status=none
tar -I zstd -cf "$root/image.zst" -C "$input" bin var new
echo 'must never be installed' >"$input/stale"
tar -I zstd -cf "$root/bad.zst" -C "$input" stale bin var new
node server.cjs "$root/image.zst" "$root/log" "$root/bad.zst" &
pid=$!
for _ in {1..100}; do
  [[ -s "$root/log.port" ]] && break
  sleep 0.05
done
base="http://127.0.0.1:$(cat "$root/log.port")"
# Never elevate the fixture. Run the real pipeline against a private destination.
sudo() {
  if [[ $1 == tar && "${fail_tar:-no}" == yes ]]; then return 2; fi
  command "$@"
}
# shellcheck disable=SC1090
source <(sed '/^install() {/,$d' staged.sh)
cp -a "$root/seed" "$dest"
for error in http-error truncated late-error corrupt stale; do
  if stage_install "$dest" "$base/$error"; then echo "Unexpected success $error"; exit 1; fi
  diff -r "$root/seed" "$dest"
  echo "$error rejected, destination unchanged"
done
if fail_tar=yes stage_install "$dest" "$base/ok"; then exit 1; fi
diff -r "$root/seed" "$dest"
echo 'tar failure rejected, destination unchanged'
mkdir "$root/outside"
mv "$dest/bin" "$dest/bin.old"
ln -s "$root/outside" "$dest/bin"
if stage_install "$dest" "$base/ok"; then exit 1; fi
test -z "$(ls -A "$root/outside")"
rm "$dest/bin"
mv "$dest/bin.old" "$dest/bin"
diff -r "$root/seed" "$dest"
echo 'symlink conflict rejected, destination unchanged'
stage_install "$dest" "$base/stale" "$base/truncated" "$base/ok"
test ! -e "$dest/stale"
cmp "$input/bin/existing" "$dest/bin/existing"
cmp "$input/new/payload" "$dest/new/payload"
cmp "$root/seed/bin/keep" "$dest/bin/keep"
cmp "$root/seed/var/lib/dpkg/status" "$dest/var/lib/dpkg/status"
cmp "$root/seed/var/lib/dpkg/status" "$dest/var/lib/dpkg/status-orig"
[[ "$(stat -c '%u %g %a' "$input/bin/existing")" = "$(stat -c '%u %g %a' "$dest/bin/existing")" ]]
[[ "$dest/bin/existing" -ef "$dest/bin/hard" && "$(readlink "$dest/bin/link")" = existing ]]
[[ -z "$(find "$dest" -name '.php-ubuntu.*')" ]]
echo 'fallback, attributes, hardlinks, symlinks and unrelated files verified'
# Inject a placement error after one successful move and record how much persisted.
cp -a "$root/seed" "$root/partial"
# shellcheck disable=SC1090
source <(sed -e '/^install() {/,$d' -e '/^for src, dst in moves:/a\
    if globals().get("moved_once"): raise OSError(errno.ENOSPC, "test move failure")\
    moved_once = True
' staged.sh)
if stage_install "$root/partial" "$base/ok" "$base/ok"; then exit 1; fi
[[ -z "$(find "$root/partial" -name '.php-ubuntu.*')" ]]
test -s "$root/partial/var/lib/dpkg/status-orig"
diff -qr "$root/seed" "$root/partial" || true
echo 'interrupted placement returned failure and left partial changes'
