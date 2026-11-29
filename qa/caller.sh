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
[[ "$ID/$VERSION_ID" == "ubuntu/$QA_OS" || "$ID/$VERSION_CODENAME" == "debian/$QA_OS" ]]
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
qa_retired='/(ondrej/(php|apache2)/ubuntu|keys/ondrej/)'
eval "$(declare -f update_lists_helper | sed '1s/^update_lists_helper /qa_unguarded_update /')"
update_lists_helper() {
  if [[ -z "${1:-}" || ! -f "$1" ]] || grep -Eq "$qa_retired" "$1"; then
    echo "Blocked APT refresh: ${1:-all}" >> "$qa_out/retired-access"
    return 1
  fi
  qa_unguarded_update "$@"
}
get() {
  if printf '%s\n' "${@:4}" | grep -Eq "$qa_retired"; then
    printf '%s\n' "${@:4}" >> "$qa_out/retired-access"
    return 1
  fi
  printf '%s\n' "${@:4}" >> "$qa_out/urls"
  qa_real_get "$@"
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
  apache*)
    qa_url="$sury/apache2/"; qa_call=(add_ppa ondrej/apache2); qa_pkg=apache2
    RUNNER_TEMP="$qa_dir/tmp"
    mkdir -p "$RUNNER_TEMP"
    # Exercise migration and coexistence with a separate active PHP source.
    write_list "$sources_format" seed/apache2 "$ppa_sp/ondrej/apache2/ubuntu" "$VERSION_CODENAME" main /usr/share/keyrings/qa-old-apache.gpg
    write_list "$sources_format" seed/php "$sury/php/" "$VERSION_CODENAME" main /usr/share/keyrings/qa-php.gpg
    qa_php_source=$(find "$list_dir" -name '*-php-*')
    qa_old_source=$(find "$list_dir" -name '*-apache2-*')
    write_list "$sources_format" obsolete/php "$sp/ondrej/php/ubuntu" "$VERSION_CODENAME" main /usr/share/keyrings/qa-retired-php.gpg
    qa_retired_php=$(find "$list_dir" -name 'obsolete-*')
    sha256sum "$qa_php_source" "$qa_old_source" > "$qa_out/seed-hashes"
    if [[ "$QA_CASE" == apache-fallback || "$QA_CASE" == apache-archives-down ]]; then
      echo 'Acquire::https::Proxy::packages.sury.org "http://127.0.0.1:1";' >> "$APT_CONFIG"
      qa_url="$ppa_sp/apache2/"
    fi
    if [[ "$QA_CASE" == apache-archives-down ]]; then
      echo 'Acquire::https::Proxy::ppa.setup-php.com "http://127.0.0.1:1";' >> "$APT_CONFIG"
    fi
    if [[ "$QA_CASE" == apache-key-fallback || "$QA_CASE" == apache-keys-down ]]; then
      curl_opts+=(--noproxy '*' --resolve packages.sury.org:443:127.0.0.1)
    fi
    if [[ "$QA_CASE" == apache-keys-down ]]; then curl_opts+=(--resolve ppa.setup-php.com:443:127.0.0.1); fi
    eval "$(declare -f update_lists_helper | sed '1s/^update_lists_helper /qa_update /')"
    update_lists_helper() {
      sed -nE 's/^URIs: (.*)$/\1/p;s/^deb \[[^]]+\] ([^ ]+).*$/\1/p' "$1" >> "$qa_out/apt-routes"
      qa_update "$@"
    } ;;
  sury-php) qa_url="$sury/php/"; qa_call=(add_ppa ondrej/php); qa_pkg=php8.2-cli ;;
  mirror-*) qa_name=${QA_CASE#mirror-}; qa_name=${qa_name%%-*}
    [[ "$QA_CASE" == *-debug* ]] || debug=release
    if [[ "$QA_CASE" == *-control ]]; then
      ppa_sp=http://127.0.0.1:18579
      python3 -m http.server 18579 --bind 127.0.0.1 --directory "$RUNNER_TEMP/qa-web" > "$qa_out/server.log" 2>&1 &
      qa_pid=$!
      trap 'kill "$qa_pid" 2>/dev/null || true; wait "$qa_pid" 2>/dev/null || true' EXIT
      curl -fsS --retry 5 --retry-connrefused "$ppa_sp/keys/sury/php.gpg" -o /dev/null
    fi
    if [[ "$qa_name" == apache ]]; then
      qa_name=apache2; qa_url="$ppa_sp/apache2"; qa_pkg=apache2
    else
      qa_url="$ppa_sp/sury"; qa_pkg=php8.2-cli
    fi
    [[ "$QA_CASE" != *-control ]] || qa_pkg=qa-php-archive
    write_list "$sources_format" restored/mirror "${ppa_sp/https:/http:}/ondrej/$qa_name/ubuntu" "$VERSION_CODENAME" main /usr/share/keyrings/qa-retired.gpg
    qa_call=(add_ppa_sp_mirror "ondrej/$qa_name") ;;
esac
printf '%s\n' "$qa_url" > "$qa_out/expected-url"
qa_rc=0
"${qa_call[@]}" > "$qa_out/caller.log" 2>&1 || qa_rc=$?
echo "$qa_rc" > "$qa_out/return-code"
touch "$qa_out/calls.tsv"
qa_result() { echo "$1" | tee "$qa_out/status"; exit 0; }
if [[ "$QA_CASE" == apache* ]]; then
  head -n1 "$qa_out/seed-hashes" | sha256sum -c -
  [[ ! -e "$qa_old_source" && ! -e "$qa_retired_php" ]]
  if [[ "$QA_CASE" == *-down ]]; then
    [[ "$qa_rc" != 0 ]]
    [[ $(find "$list_dir" -type f | wc -l) == 1 ]]
    qa_result refused
  fi
  [[ "$qa_rc" == 0 && ! -e "$qa_old_source" ]]
  qa_stage_count=$(wc -l < "$qa_out/apt-routes")
  write_list "$sources_format" restored/apache2 "${sp/https:/http:}/ondrej/apache2/ubuntu" "$VERSION_CODENAME" main /usr/share/keyrings/qa-old-apache.gpg
  add_ppa ondrej/apache2
  [[ ! -e "$list_dir/restored-$ID-apache2-$VERSION_CODENAME.$(get_sources_extension "$sources_format")" ]]
  [[ $(wc -l < "$qa_out/apt-routes") == "$qa_stage_count" ]]
  update_ppa ondrej/apache2
  [[ $(wc -l < "$qa_out/apt-routes") -eq $((qa_stage_count+1)) ]]
  tail -1 "$qa_out/apt-routes" | grep -Fx "$qa_url"
fi
mapfile -t qa_sources < <(find "$list_dir" -type f ! -name 'seed-*-php-*')
[[ ${#qa_sources[@]} != 0 ]] || qa_result no-source
[[ ${#qa_sources[@]} == 1 ]]
qa_source=${qa_sources[0]}
cp "$qa_source" "$qa_out/source"
if grep -Fq -e "$ppa_sp/sury" -e "$ppa_sp/apache2" "$qa_source"; then
  grep -Eq '^By-Hash: force$| by-hash=force( |])' "$qa_source"
elif grep -Eq '^By-Hash: force$| by-hash=force( |])' "$qa_source"; then
  exit 1
fi
if [[ "$QA_CASE" == sury-php && "$ID" == ubuntu ]] && grep -Fq 'https://ppa.setup-php.com/sury/' "$qa_source"; then
  echo 'https://ppa.setup-php.com/sury/' > "$qa_out/expected-url"
fi
qa_key=$(sed -nE 's/^Signed-By: (.*)$/\1/p;s/^deb \[.*signed-by=([^] ]+).*$/\1/p' "$qa_source")
[[ -s "$qa_key" ]] || qa_result no-key
gpg --batch --show-keys --with-colons "$qa_key" > "$qa_out/key" 2>/dev/null || qa_result invalid-key
qa_opts=(-o "Dir::Etc::sourcelist=$qa_source" -o Dir::Etc::sourceparts=- -o Dir::State::status=/dev/null)
qa_status=verified
strict_update() { sudo apt-get "${qa_opts[@]}" -o APT::Update::Error-Mode=any "$@" update; }
if ! strict_update > "$qa_out/apt.log" 2>&1; then
  cp "$qa_out/apt.log" "$qa_out/apt-initial.log"
  if grep -Eq 'Hash Sum mismatch|File has unexpected size' "$qa_out/apt.log"; then
    sleep 5
    if ! strict_update -o Acquire::https::No-Cache=true > "$qa_out/apt.log" 2>&1; then
      [[ "$QA_CASE" == sury-php ]] && grep -Eq 'Hash Sum mismatch|File has unexpected size' "$qa_out/apt.log" || qa_result update-failed
      # Enter the normal Ubuntu selection route after an authenticated upstream mismatch.
      rm -f "${RUNNER_TEMP:-/tmp}/os_lists_${qa_source##*/}"
      add_ppa ondrej/php > "$qa_out/selection.log" 2>&1 || qa_result update-failed
      qa_managed=$(find "$list_dir" -name 'setup-php-*-sury-*' -type f -print -quit)
      cp "$qa_managed" "$qa_out/managed-source"
      qa_opts[1]="Dir::Etc::sourcelist=$qa_managed"
      strict_update > "$qa_out/apt-selected.log" 2>&1 || qa_result update-failed
      qa_status=verified-after-reselection
    fi
  else
    qa_result update-failed
  fi
fi
if [[ "$QA_CASE" == mirror-php-debug-control ]]; then
  qa_debug_index=$(apt-get "${qa_opts[@]}" indextargets --format '$(FILENAME)' 'Identifier: Packages' 'Component: main/debug')
  [[ -s "$qa_debug_index" ]]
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
if [[ "$QA_CASE" == bazel ]]; then
  sudo dpkg -i "$qa_deb" > "$qa_out/install" 2>&1
  /usr/bin/bazel --version | tee "$qa_out/bazel-version"
fi
qa_result "$qa_status"
