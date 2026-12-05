#!/usr/bin/env bash
# Run the real helper against a clean list directory. Restrict every downstream
# package operation to its selected source so a distro or installed PHP cannot pass.
set -Eeo pipefail
trap 'echo "Failed at ${BASH_SOURCE[0]}:$LINENO: $BASH_COMMAND" >&2' ERR
. /etc/os-release
. "$GITHUB_WORKSPACE/action/src/scripts/unix.sh"
. "$GITHUB_WORKSPACE/action/src/scripts/tools/ppa.sh"
runner=$RUNNER_MODE
debug=release
name=$1
scratch=$(mktemp -d)
chmod 755 "$scratch"
export RUNNER_TEMP="$scratch/temp"
sources_format=$(get_sources_format)
list_dir="$scratch/sources" key_dir="$scratch/keys"
mkdir -p "$RUNNER_TEMP" "$list_dir" "$key_dir" "$scratch/download" "$scratch/index"
export APT_CONFIG="$scratch/apt.conf"
cat > "$APT_CONFIG" <<APT
Dir::State::lists "$scratch/index";
Dir::Cache::pkgcache "";
Dir::Cache::srcpkgcache "";
Acquire::Retries "1";
Acquire::https::Timeout "15";
Acquire::http::Timeout "15";
APT
sudo() { /usr/bin/sudo env "APT_CONFIG=$APT_CONFIG" "$@"; }
out="$GITHUB_WORKSPACE/results/$name"
mkdir -p "$out"
add_rc=0
case "$name" in
php|apache2)
  pkg=apache2
  [[ "$name" != php ]] || pkg=php8.2-cli
  add_ppa "ondrej/$name" || add_rc=$?
  printf '%s\n' "$add_rc" > "$out/add-status"
  ;;
bazel|kitware|blackfire)
  # Drive the real caller and record the requested install. Download the package from
  # that source explicitly below. Bazel only publishes amd64 packages in its APT repo.
  install_packages() { printf '%s\n' "$*" >> "$out/installs"; }
  case "$name" in
    bazel)
      . "$GITHUB_WORKSPACE/action/src/scripts/tools/grpc_php_plugin.sh"
      command() { if [[ "$1 $2" == '-v bazel' ]]; then return 1; fi; builtin command "$@"; }
      add_bazel || add_rc=$?; pkg=bazel ;;
    kitware)
      . "$GITHUB_WORKSPACE/action/src/scripts/extensions/couchbase.sh"
      runner=self-hosted
      add_couchbase_cxxlibs || add_rc=$?; pkg=cmake ;;
    blackfire)
      . "$GITHUB_WORKSPACE/action/src/scripts/tools/blackfire.sh"
      sudo mkdir -p /etc/blackfire; sudo touch /etc/blackfire/agent
      add_blackfire_linux || add_rc=$?; pkg=blackfire ;;
  esac ;;
esac
mapfile -t files < <(find "$list_dir" -type f)
[[ ${#files[@]} -eq 1 ]]
source_path=${files[0]}
cp "$source_path" "$out/source"
opts=(-o "Dir::Etc::sourcelist=$source_path" -o Dir::Etc::sourceparts=- -o Dir::State::status=/dev/null)
sudo apt-get "${opts[@]}" -o APT::Update::Error-Mode=any update
key=$(sed -nE 's/^Signed-By: (.*)$/\1/p;s/^deb \[.*signed-by=([^] ]+).*$/\1/p' "$source_path")
gpg --batch --show-keys --with-colons "$key" > "$out/key"
if [[ "$name" == php || "$name" == apache2 ]]; then
  origin=$(sed -nE 's/^URIs: (.*)$/\1/p;s/^deb (\[[^]]+\] )?([^ ]+) .*/\2/p' "$source_path")
  if [[ "$REVISION" == develop ]]; then
    mirror=sury; [[ "$name" != apache2 ]] || mirror=apache2
    [[ "${origin%/}" == "$sury/$name" || "${origin%/}" == "$ppa_sp/$mirror" ]]
    if [[ "${origin%/}" == "$ppa_sp/$mirror" ]]; then grep -Eq '^By-Hash: force$| by-hash=force( |])' "$source_path"; fi
  fi
fi
apt-get "${opts[@]}" indextargets --format '$(FILENAME)' 'Identifier: Packages' > "$out/indexes"
if [[ "$name" == bazel && ! -s "$out/indexes" && "$ARCH" == arm64 ]]; then
  # Check the architecture declaration in the InRelease APT just authenticated.
  grep -Fx 'Architectures: amd64' "$scratch/index/"*InRelease
  if apt-get "${opts[@]}" --print-uris download "$pkg"; then exit 1; fi
  echo 'Verified amd64-only Bazel archive on native arm64'
  exit "$add_rc"
fi
while read -r index; do [[ -s "$index" ]] && break; done < "$out/indexes"
[[ -n "$index" && -s "$index" ]]
cd "$scratch/download"
apt-get "${opts[@]}" --print-uris download "$pkg" | tee "$out/uri"
apt-get "${opts[@]}" download "$pkg"
debs=(*.deb)
[[ ${#debs[@]} == 1 && "$(dpkg-deb -f "${debs[0]}" Package)" == "$pkg" ]]
pkg_arch=$(dpkg-deb -f "${debs[0]}" Architecture)
[[ "$pkg_arch" == all || "$pkg_arch" == "$(dpkg --print-architecture)" ]]
dpkg-deb -f "${debs[0]}" Package Version Architecture | tee "$out/package"
sha256sum "${debs[0]}" > "$out/sha256"
exit "$add_rc"
