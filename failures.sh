#!/usr/bin/env bash
set -euo pipefail
root=$(mktemp -d)
cleanup() {
  if [[ -n "${pid:-}" ]]; then kill "$pid" || true; fi
  rm -rf "$root"
}
trap cleanup EXIT
mkdir -p "$root/input/var/lib/dpkg" "$root/live/var/lib/dpkg"
echo archive >"$root/input/var/lib/dpkg/status"
dd if=/dev/urandom of="$root/input/payload" bs=1048576 count=4
tar -I zstd -cf "$root/image.zst" -C "$root/input" var payload
node server.cjs "$root/image.zst" "$root/http" &
pid=$!
for _ in {1..400}; do
  [[ -s "$root/http.port" ]] && break
  sleep 0.05
done
base="http://127.0.0.1:$(cat "$root/http.port")"
export root base
# Redirect each actual mirror to the corresponding simulated HTTP response.
curl() {
  printf '%s\n' "$2" >>"$root/urls"
  local n
  n=$(wc -l <"$root/urls")
  command curl "$1" "$base/$(sed -n "${n}p" "$root/scenario")"
}
# Run the real installer without privileges. Only tar and the backup operate on files.
sudo() {
  local args=("$@")
  case "$1" in
    cp)
      [[ $case_name != backup ]] || return 1
      cp "$root/live/var/lib/dpkg/status" "$root/live/var/lib/dpkg/status-orig" ;;
    rm) return 0 ;;
    tar)
      [[ $case_name != tar ]] || return 2
      [[ "${args[8]}" == / ]] || return 2
      args[8]="$root/live"
      command "${args[@]}" ;;
    *) echo "Unexpected post-install step $1" >>"$root/after"; return 1 ;;
  esac
}
export -f curl sudo
# Run only the installer functions for successful cases. A failed install must
# return before any setup action in the unmodified script.
sed '/^merge_status() {/,$d' candidate.sh >"$root/extract.sh"
printf 'tar_file=archive.tar.zst\ninstall || exit 1\n' >>"$root/extract.sh"
hosts=(github.com artifacts.php-ubuntu.setup-php.com artifacts.setup-php.com dl.cloudsmith.io)
trial() {
  export case_name=$1
  local expected=$2 count=$3 rc=0
  shift 3
  printf '%s\n' "$@" >"$root/scenario"
  : >"$root/urls"
  rm -f "$root/live/payload" "$root/after" "$root/live/var/lib/dpkg/status-orig"
  echo live >"$root/live/var/lib/dpkg/status"
  if [[ $expected = success ]]; then
    bash "$root/extract.sh" || rc=$?
    [[ $rc = 0 ]]
    cmp "$root/live/payload" "$root/input/payload"
  else
    bash candidate.sh 8.4 release nts || rc=$?
    [[ $rc != 0 && ! -e "$root/after" ]]
  fi
  grep -Fx live "$root/live/var/lib/dpkg/status" >/dev/null
  [[ $(wc -l <"$root/urls") -eq $count ]]
  for ((i=0;i<count;i++)); do
    [[ "$(sed -n "$((i+1))p" "$root/urls")" = "https://${hosts[i]}/"* ]]
  done
  echo "PASS $case_name $expected attempts=$count"
}
trial primary success 1 ok
trial second success 2 http-error ok
trial third success 3 truncated corrupt ok
trial last success 4 late-error http-error truncated ok
trial exhausted failure 4 http-error truncated corrupt late-error
trial tar failure 4 ok ok ok ok
trial backup failure 0 http-error

# Invoke get on its own and use real curl, including late transfer failures.
unset -f curl
sudo() {
  [[ $1 == tar && ${9} == "$root/other path" ]] || return 2
  command "$@"
}
source <(sed '/^install() {/,$d' candidate.sh)
mkdir -p "$root/other path/var/lib/dpkg"
echo original >"$root/other path/var/lib/dpkg/status"
: >"$root/http"
get -C "$root/other path" "$base/late-error" "$base/corrupt" "$base/ok" "$base/unused"
cmp "$root/other path/payload" "$root/input/payload"
grep -Fx original "$root/other path/var/lib/dpkg/status"
diff -u <(printf '/late-error\n/corrupt\n/ok\n') "$root/http"
echo "PASS custom extraction directory"
: >"$root/http"
get "$root/local file" "$base/http-error" "$base/truncated" "$base/ok" "$base/unused"
cmp "$root/local file" "$root/image.zst"
diff -u <(printf '/http-error\n/truncated\n/ok\n') "$root/http"
echo "PASS download-only fallback"
: >"$root/http"
if get "$root/bad" "$base/http-error" "$base/late-error"; then exit 1; fi
diff -u <(printf '/http-error\n/late-error\n') "$root/http"
echo "PASS download-only exhausted"
