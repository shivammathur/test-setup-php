#!/usr/bin/env bash
# Variables from the sourced implementation are referenced dynamically.
# shellcheck disable=SC2034,SC2154,SC2024
set -eo pipefail
qa_ref=$1
qa_action="$GITHUB_WORKSPACE/$qa_ref"
qa_out="$GITHUB_WORKSPACE/evidence/$qa_ref"
qa_dir=$(mktemp -d /tmp/qa-add-list-XXXXXX)
chmod 755 "$qa_dir"
mkdir -p "$qa_out" "$qa_dir"/{sources,keys,indexes,download}
. /etc/os-release
[[ "$ID/$VERSION_ID" == "ubuntu/$QA_OS" ]]
. "$qa_action/src/scripts/unix.sh"
. "$qa_action/src/scripts/tools/ppa.sh"
. "$qa_action/src/scripts/extensions/couchbase.sh"
. "$qa_action/src/scripts/tools/grpc_php_plugin.sh"
. "$qa_action/src/scripts/tools/blackfire.sh"
runner=github
debug=debug
curl_opts+=(--connect-timeout 5 --max-time 20)
sources_format=$(get_sources_format)
list_dir="$qa_dir/sources"
key_dir="$qa_dir/keys"
list_file="$qa_dir/absent"
sudo find /tmp -maxdepth 1 -name 'os_lists*' -type f -delete
export APT_CONFIG="$qa_dir/apt.conf"
cat > "$APT_CONFIG" <<APT
Dir::State::lists "$qa_dir/indexes";
Dir::Etc::sourcelist "$list_file";
Dir::Etc::sourceparts "$list_dir";
Dir::Cache::pkgcache "";
Dir::Cache::srcpkgcache "";
Acquire::http::Timeout "15";
Acquire::https::Timeout "15";
Acquire::Retries "1";
APT
sudo() { /usr/bin/sudo env "APT_CONFIG=$APT_CONFIG" "$@"; }
# Preserve the production add_list and get implementations while recording callers.
eval "$(declare -f add_list | sed '1s/^add_list /qa_real_add_list /')"
eval "$(declare -f get | sed '1s/^get /qa_real_get /')"
add_list() {
  printf '%s:%s\t%s\t%s\n' "${BASH_SOURCE[1]#"$qa_action/"}" "${BASH_LINENO[0]}" "${FUNCNAME[1]}" "$*" >> "$qa_out/calls.tsv"
  qa_real_add_list "$@"
}
get() {
  local -a qa_args=("$@")
  if [[ "$QA_CASE" == bazel-current-key && "${qa_args[3]}" == https://bazel.build/bazel-release.pub.gpg ]]; then
    qa_args[3]=https://releases.bazel.build/bazel-release.pub.gpg
  fi
  printf '%s\n' "${qa_args[@]:3}" >> "$qa_out/urls"
  qa_real_get "${qa_args[@]}"
}
install_packages() { printf '%s\n' "$*" >> "$qa_out/requested-packages"; }
command() {
  if [[ "$QA_CASE" == bazel* && "$1" == -v && "${2:-}" == bazel ]]; then return 1; fi
  builtin command "$@"
}
qa_url=
qa_suite="$VERSION_CODENAME"
qa_component=main
case "$QA_CASE" in
  kitware) runner=self-hosted; qa_url=https://apt.kitware.com/ubuntu/; qa_call=(add_couchbase_cxxlibs); qa_pkg=cmake ;;
  bazel*) qa_url=https://storage.googleapis.com/bazel-apt; qa_suite=stable; qa_component=jdk1.8; qa_call=(add_bazel); qa_pkg=bazel ;;
  blackfire) qa_url=http://packages.blackfire.io/debian; qa_suite=any; qa_call=(add_blackfire_linux); qa_pkg=blackfire; sudo mkdir -p /etc/blackfire; sudo touch /etc/blackfire/agent ;;
  generic-ppa) qa_url="$lpc_ppa/git-core/ppa/ubuntu"; qa_call=(add_ppa git-core/ppa); qa_pkg=git ;;
  apache) qa_url="$lpc_ppa/ondrej/apache2/ubuntu"; [[ "$VERSION_ID" != 26.04 ]] || qa_url="$sury/apache2/"; qa_call=(add_ppa ondrej/apache2); qa_pkg=apache2 ;;
  sury-php) qa_url="$sury/php/"; qa_call=(add_sury_list ondrej/php); qa_pkg=php8.2-cli ;;
  sury-apache) qa_url="$sury/apache2/"; qa_call=(add_sury_list ondrej/apache2); qa_pkg=apache2 ;;
  mirror-*) qa_name=${QA_CASE#mirror-}; qa_name=${qa_name%%-*}
    [[ "$QA_CASE" == *-debug* ]] || debug=release
    if [[ "$QA_CASE" == *-control ]]; then
      ppa_sp=http://127.0.0.1:18579
      python3 -m http.server 18579 --bind 127.0.0.1 --directory "$RUNNER_TEMP/qa-web" > "$qa_out/server.log" 2>&1 &
      qa_pid=$!
      trap 'kill "$qa_pid" 2>/dev/null || true; wait "$qa_pid" 2>/dev/null || true' EXIT
      curl -fsS --retry 5 --retry-connrefused "$ppa_sp/keys/ondrej/apache2.gpg" -o /dev/null
    fi
    [[ "$qa_name" != apache ]] || qa_name=apache2
    qa_url="$ppa_sp/ondrej/$qa_name/ubuntu"; qa_call=(add_ppa_sp_mirror "ondrej/$qa_name")
    case "$qa_name" in php) qa_pkg=php8.2-cli ;; apache2) qa_pkg=apache2 ;; esac
    [[ "$QA_CASE" != *-control ]] || qa_pkg=qa-apache-archive ;;
esac
printf '%s\n' "$qa_url" > "$qa_out/expected-url"
qa_rc=0
"${qa_call[@]}" > "$qa_out/caller.log" 2>&1 || qa_rc=$?
echo "$qa_rc" > "$qa_out/return-code"
test -s "$qa_out/calls.tsv"
qa_result() { echo "$1" | tee "$qa_out/status"; exit 0; }
if [[ "$QA_CASE" == bazel || "$QA_CASE" == mirror-apache ]]; then
  if [[ "$QA_CASE" == bazel ]]; then qa_probe=(https://bazel.build/bazel-release.pub.gpg); else qa_probe=("$qa_url/dists/$qa_suite/InRelease" "$qa_url/dists/$qa_suite/Release"); fi
  for qa_endpoint in "${qa_probe[@]}"; do
    curl -Ls --max-time 20 -w "%{http_code} $qa_endpoint\n" -o /dev/null "$qa_endpoint" >> "$qa_out/http"
  done
fi
mapfile -t qa_sources < <(find "$list_dir" -type f)
[[ ${#qa_sources[@]} != 0 ]] || qa_result no-source
[[ ${#qa_sources[@]} == 1 ]]
qa_source=${qa_sources[0]}
cp "$qa_source" "$qa_out/source"
qa_key=$(sed -nE 's/^Signed-By: (.*)$/\1/p;s/^deb \[.*signed-by=([^] ]+).*$/\1/p' "$qa_source")
[[ -s "$qa_key" ]] || qa_result no-key
gpg --batch --show-keys --with-colons "$qa_key" > "$qa_out/key" 2>/dev/null || qa_result invalid-key
qa_opts=(-o "Dir::Etc::sourcelist=$qa_source" -o Dir::Etc::sourceparts=- -o Dir::State::status=/dev/null)
if ! sudo apt-get "${qa_opts[@]}" -o APT::Update::Error-Mode=any update > "$qa_out/apt.log" 2>&1; then
  grep -Eq 'Hash Sum mismatch|File has unexpected size' "$qa_out/apt.log" || qa_result update-failed
  cp "$qa_out/apt.log" "$qa_out/apt-initial.log"
  sleep 5
  sudo apt-get "${qa_opts[@]}" -o Acquire::https::No-Cache=true -o APT::Update::Error-Mode=any update > "$qa_out/apt.log" 2>&1 || qa_result update-failed
fi
if [[ "$QA_CASE" == mirror-php && "$VERSION_ID" == 26.04 ]]; then
  # APT has authenticated this InRelease with the source's Signed-By key.
  qa_release=$(find "$qa_dir/indexes" -maxdepth 1 -name '*_InRelease' -print -quit)
  if grep -E '^ +e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855 +0 +main/binary-amd64/Packages$' "$qa_release" > "$qa_out/empty-index"; then
    qa_result empty-archive
  fi
fi
apt-get "${qa_opts[@]}" indextargets --format '$(FILENAME)' 'Identifier: Packages' "Component: $qa_component" > "$qa_out/indexes"
qa_index=$(head -n 1 "$qa_out/indexes")
[[ -s "$qa_index" ]] || qa_result no-packages
cd "$qa_dir/download"
apt-get "${qa_opts[@]}" --print-uris download "$qa_pkg" > "$qa_out/uris" 2>&1 || qa_result no-candidate
apt-get "${qa_opts[@]}" download "$qa_pkg" >> "$qa_out/download.log" 2>&1 || qa_result download-failed
qa_deb=$(find . -name '*.deb' -print -quit)
[[ -n "$qa_deb" && "$(dpkg-deb -f "$qa_deb" Package)" == "$qa_pkg" ]]
dpkg-deb -f "$qa_deb" Package Version Architecture > "$qa_out/package"
sha256sum "$qa_deb" > "$qa_out/sha256"
qa_result verified
