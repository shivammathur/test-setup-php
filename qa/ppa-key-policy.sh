#!/usr/bin/env bash
set -eo pipefail
ID=ubuntu
VERSION_CODENAME=jammy
. "${ACTION_DIR:-$GITHUB_WORKSPACE/action}/src/scripts/tools/ppa.sh"
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
export GNUPGHOME="$root/gnupg"
mkdir -m 700 "$GNUPGHOME"
gpg --batch --passphrase '' --quick-generate-key 'Key QA <apt@example.invalid>' ed25519 sign 1d
gpg --batch --export > "$root/public.gpg"
requests="$root/requests"
dest="$root/result.gpg"
example_fp=0123456789ABCDEF0123456789ABCDEF01234567
api=up
respond_at=
get() {
  local mode=$1 file=$3 url
  shift 3
  for url; do
    printf '%s\n' "$url" >> "$requests"
    if [[ "$mode" = -s ]]; then
      case "$url" in
        https://api.launchpad.net/*)
          [[ "$api" = up ]] || return 1
          printf '{"signing_key_fingerprint":"%s"}\n' "$example_fp" ;;
        *.fingerprint) [[ "$api" = mirror ]] || return 1; echo "$example_fp" ;;
        *) return 1 ;;
      esac
      return 0
    fi
    if [[ "$url" = "$respond_at" ]]; then
      cp "$root/public.gpg" "$file"
      return 0
    fi
  done
  return 1
}
assert_no_mirror() { if grep -Fq "$ppa_sp/" "$requests"; then cat "$requests"; return 1; fi; }
reset_trace() { : > "$requests"; respond_at=; api=up; }
servers=()
for server in "${sks[@]}"; do servers+=("$server/pks/lookup?op=get&options=mr&exact=on&search=0x$example_fp"); done
for repo in git-core/ppa ondrej/nginx other/php other/apache2; do
  reset_trace
  respond_at=${servers[1]}
  add_key "$repo" "$lpc_ppa/$repo/ubuntu" jammy '' "$dest"
  diff -u <(printf '%s\n' "${lp_api[0]}/~${repo%/*}/+archive/ubuntu/${repo#*/}" "${servers[0]}" "${servers[1]}") "$requests"
  reset_trace
  if add_key "$repo" "$lpc_ppa/$repo/ubuntu" jammy '' "$dest"; then exit 1; fi
  diff -u <(printf '%s\n' "${lp_api[0]}/~${repo%/*}/+archive/ubuntu/${repo#*/}" "${servers[@]}") "$requests"
  reset_trace
  api=down
  if add_key "$repo" "$lpc_ppa/$repo/ubuntu" jammy '' "$dest"; then exit 1; fi
  diff -u <(printf '%s\n' "${lp_api[0]}/~${repo%/*}/+archive/ubuntu/${repo#*/}" "${lp_api[1]}/~${repo%/*}/+archive/ubuntu/${repo#*/}") "$requests"
  if add_ppa_sp_mirror "$repo"; then exit 1; fi
  assert_no_mirror
done
for url in https://vendor.example/key.gpg https://ftp.debian.org/vendor/key.gpg "$lpc_ppa/other/php/ubuntu/key.gpg"; do
  reset_trace
  respond_at=$url
  add_key other/php "$lpc_ppa/other/php/ubuntu" jammy "$url" "$dest"
  diff -u <(echo "$url") "$requests"
  reset_trace
  if add_key other/php "$lpc_ppa/other/php/ubuntu" jammy "$url" "$dest"; then exit 1; fi
  diff -u <(echo "$url") "$requests"
done
reset_trace
cp "$root/public.gpg" "$root/local.gpg"
add_key other/php "$lpc_ppa/other/php/ubuntu" jammy "$root/local.gpg" "$root/local.gpg"
test ! -s "$requests"
for repo in ondrej/php ondrej/apache2; do
  reset_trace
  api=mirror
  respond_at="$ppa_sp/keys/$repo.gpg"
  add_key "$repo" "$lpc_ppa/$repo/ubuntu" jammy '' "$dest" "$respond_at"
  uri="~${repo%/*}/+archive/ubuntu/${repo#*/}"
  diff -u <(printf '%s\n' "${lp_api[0]}/$uri" "${lp_api[1]}/$uri" "$ppa_sp/keys/$repo.fingerprint" "${servers[@]}" "$respond_at") "$requests"
done
if [[ -e /etc/os-release ]]; then
  . /etc/os-release
  debug=release runner=self-hosted
  key_dir="$root/keys" list_dir="$root/lists"
  mkdir -p "$key_dir" "$list_dir"
  set_base_version() { :; }
  is_ubuntu_ppa_up() { return 0; }
  update_lists() { :; }
  for repo in git-core/ppa ondrej/nginx other/php; do
    reset_trace
    respond_at=${servers[0]}
    echo "deb $ppa_sp/ondrej/php/ubuntu $VERSION_CODENAME main" > "$list_dir/sp-protected.list"
    add_ppa "$repo"
    test -f "$list_dir/sp-protected.list"
    grep -lrF "$lpc_ppa/$repo/ubuntu" "$list_dir" >/dev/null
    assert_no_mirror
  done
  if [[ "$VERSION_ID" != 26.04 ]]; then
    reset_trace
    respond_at="$ppa_sp/keys/ondrej/apache2.gpg"
    add_ppa ondrej/apache2
    grep -Fxq "$respond_at" "$requests"
    test -f "$list_dir/sp-protected.list"
  else
    reset_trace
    respond_at="$ppa_sp/keys/sury/apache2.gpg"
    add_ppa ondrej/apache2
    diff -u <(printf '%s\n' "$sury/apache2/apt.gpg" "$respond_at") "$requests"
  fi
fi
echo 'Verified local keys, supplied key URLs, SKS lookups, mirror eligibility and unrelated PPA setup.'
