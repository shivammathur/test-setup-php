#!/usr/bin/env bash
set -Eeuo pipefail
work=$(mktemp -d)
trap 'tail -26 "$work/output" 2>/dev/null || true; echo "Failure at $LINENO"' ERR
. /etc/os-release
echo "Image=$IMAGE Runner=$RUNNER_ENVIRONMENT OS=$ID$VERSION_ID arch=$(arch) package=$VARIANT"
[[ $RUNNER_ENVIRONMENT == github-hosted && ${IMAGE%-arm} == "$ID-$VERSION_ID" ]]
platform=$ID$VERSION_ID
if [[ $IMAGE == *-arm ]]; then
  [[ $(arch) == aarch64 ]]
  platform+=_arm64
else
  [[ $(arch) == x86_64 ]]
fi
series=8.4
manifest="/etc/php/$series/.php-builder-manifest"
bin=/usr/bin/php$series
build=${VARIANT%%-*}
flavour=release
suffix=''
if [[ $build == zts ]]; then suffix=-zts; fi
case $VARIANT in
  *-dbgsym) flavour=debug; suffix+=-dbgsym ;;
  *-asan) flavour=asan; suffix+=-asan ;;
esac
url=https://github.com/shivammathur/php-builder/releases
for attempt in 1 2 3 4; do
  curl -fsSL --retry 2 --max-time 40 "$url/latest/download/install.sh" -o install.sh
  if sha256sum -c install.sha256; then break; fi
  if [[ $attempt == 4 ]]; then exit 1; fi
  sleep 20
done
curl -fsSL --retry 2 --max-time 40 "$url/download/8.7/install.sh" -o "$work/8.7.sh"
cmp "$work/8.7.sh" install.sh
echo "Verified latest and 8.7 release downloads"
# An invalid manifest must force extraction even on an image with matching PHP.
sudo mkdir -p "/etc/php/$series"
echo stale | sudo tee "$manifest" >/dev/null
run_pass() {
  local stage=$1 runner=github start end result trace sha id
  trace="$work/$stage.trace"
  echo "Starting $stage in $runner mode"
  start=$EPOCHREALTIME
  BASH_XTRACEFD=4 bash -x ./install.sh "$runner" "$series" "$build" "$flavour" 4>"$trace" >"$work/output" 2>&1
  end=$EPOCHREALTIME
  grep -Fxq "+ install github" "$trace"
  if grep -Eq '^\++ extract_build ' "$trace"; then
    result=install
    grep -Fq "extract_build php_$series$suffix+$platform.tar.zst " "$trace"
    test -s "$manifest"
    sha=$(sha256sum "$bin")
    [[ $(<"$manifest") == "8.4.29$suffix ${sha%% *}" ]]
  else
    result=reuse
    grep -Fq '+ check_php_manifest' "$trace"
    if grep -Eq '^\++ (.*apt-get |setup_php_deps|github_deps|.*curl |get -q |extract_build |switch_version|configure$)' "$trace"; then return 1; fi
    [[ $(stat -Lc '%i %s %z' "$bin" "/usr/bin/php-config$series") == "$before" ]]
  fi
  [[ $(command -v php) -ef $bin && $(command -v php-config) -ef /usr/bin/php-config$series ]]
  [[ -s /etc/php/$series/cli/php.ini && -f /etc/php/$series/cli/conf.d/99-pecl.ini ]]
  [[ $(php-config --version) == 8.4.29 ]]
  [[ $(php-config --extension-dir) == "/usr/lib/php/20240924${suffix%-dbgsym}" ]]
  [[ $(php -n -r 'echo PHP_VERSION, " ", PHP_EXTENSION_DIR, PHP_ZTS ? " zts" : " nts";') == "8.4.29 /usr/lib/php/20240924${suffix%-dbgsym} $build" ]]
  if [[ $flavour == debug ]]; then
    id=$(readelf -n "$bin" | awk '/Build ID:/ {print $3}')
    [[ $id =~ ^[0-9a-f]{40}$ && -s /usr/lib/debug/.build-id/${id:0:2}/${id:2}.debug ]]
  fi
  if [[ $stage == warm ]]; then
    grep -Fq "sha256sum $bin" "$trace"
    [[ $(stat -Lc '%i %s %z' "$manifest") == "$saved" ]]
  fi
  printf 'MEASURE %s %s %s %.3f\n' "$stage" "$runner" "$result" "$(awk -v t="$end" -v s="$start" 'BEGIN {print t-s}')"
  case $stage in
    cold) [[ $result == install ]] ;;
    warm) [[ $result == reuse ]] ;;
    missing)
      if [[ $flavour == debug ]]; then [[ $result == install ]]; else [[ $result == reuse && ! -e $manifest ]]; fi ;;
  esac
}
run_pass cold
before=$(stat -Lc '%i %s %z' "$bin" "/usr/bin/php-config$series")
saved=$(stat -Lc '%i %s %z' "$manifest")
run_pass warm
sudo mv "$manifest" "$work/original-manifest"
run_pass missing
