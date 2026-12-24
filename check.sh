#!/usr/bin/env bash
set -Eeuo pipefail
work=$(mktemp -d)
trap 'tail -26 "$work/output" 2>/dev/null || true; echo "Failure at $LINENO"' ERR
. /etc/os-release
echo "Environment=$ENV_NAME Runner=${RUNNER_ENVIRONMENT:-unknown} OS=$ID$VERSION_ID arch=$(arch) package=$VARIANT"
mode=self-hosted
if [[ $ENV_NAME == github ]]; then mode=github; fi
if [[ $ENV_NAME == self-hosted ]]; then test "$RUNNER_ENVIRONMENT" = self-hosted; fi
if [[ $ENV_NAME == container ]] && { ! command -v sudo >/dev/null || ! command -v curl >/dev/null || [[ ! -f /etc/ssl/certs/ca-certificates.crt ]]; }; then
  apt-get -o Acquire::Retries=3 update -qq
  apt-get -o Acquire::Retries=3 install -y --no-install-recommends ca-certificates curl sudo >/dev/null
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
curl -fsSL --retry 3 --retry-all-errors "https://github.com/shivammathur/php-builder/releases/download/$series/install.sh" -o "$work/install.sh"
echo "9138884ed81d289302cce41992292201c52693056ee9361f1331048d10c35fdf  $work/install.sh" | sha256sum -c -
# Start with a different active PHP on images that already select 8.4.
if [[ $(command -v php || true) -ef $bin ]]; then
  for alt in 8.6 8.5 8.3 8.2; do
    if [[ -x /usr/bin/php$alt ]]; then sudo update-alternatives --set php "/usr/bin/php$alt"; break; fi
  done
fi
run_pass() {
  local stage=$1 runner=$2 start end result trace sha id
  trace="$work/$stage.trace"
  echo "Starting $stage"
  start=$EPOCHREALTIME
  BASH_XTRACEFD=4 bash -c 'PS4="+\${EPOCHREALTIME} "; set -x; source "$0" "$@"' "$work/install.sh" "$runner" "$series" "$build" "$flavour" 4>"$trace" >"$work/output" 2>&1
  end=$EPOCHREALTIME
  awk -v start="$start" '/^\++[0-9]+\.[0-9]+ / && $2 ~ /^(install|setup_php_deps|local_deps|install_packages|update_lists|get|check_php_manifest|extract_build|add_pear|configure|switch_version|wait|check_brotli_security)$/ { sub(/^\++/,"",$1); printf "At %.3fs %s\n",$1-start,$2 }' "$trace"
  sed -Ei 's/^(\++)[0-9]+\.[0-9]+ /\1 /' "$trace"
  if grep -Eq '^\++ extract_build ' "$trace"; then
    result=install
    grep -Fq "extract_build php_$series$suffix+" "$trace"
    test -s "$manifest"
    sha=$(sha256sum "$bin")
    [[ $(<"$manifest") == "8.4.29$suffix ${sha%% *}" ]]
  else
    result=reuse
    grep -Fq '+ check_php_manifest' "$trace"
    if grep -Eq '^\++ (.*apt-get |get -q |extract_build |switch_version|configure$)' "$trace"; then return 1; fi
    [[ $(stat -Lc '%i %s %z' "$bin" "/usr/bin/php-config$series") == "$before" ]]
  fi
  [[ $(command -v php) -ef $bin && $(command -v php-config) -ef /usr/bin/php-config$series ]]
  [[ $(php-config --version) == 8.4.29 ]]
  [[ $(php-config --extension-dir) == "/usr/lib/php/20240924${suffix%-dbgsym}" ]]
  [[ $(php -n -r 'echo PHP_VERSION, " ", PHP_EXTENSION_DIR, PHP_ZTS ? " zts" : " nts";') == "8.4.29 /usr/lib/php/20240924${suffix%-dbgsym} $build" ]]
  if [[ $flavour == debug ]]; then
    id=$(readelf -n "$bin" | awk '/Build ID:/ {print $3}')
    [[ $id =~ ^[0-9a-f]{40}$ && -s /usr/lib/debug/.build-id/${id:0:2}/${id:2}.debug ]]
  fi
  printf 'MEASURE %s %s %s %.3f\n' "$stage" "$runner" "$result" "$(awk -v t="$end" -v s="$start" 'BEGIN {print t-s}')"
  case $stage in
    cold) [[ $result == install ]] ;;
    warm) [[ $result == reuse || $runner == github ]] ;;
    eligible) [[ $result == reuse ]] ;;
    missing)
      if [[ $flavour == debug ]]; then [[ $result == install ]]; else [[ $result == reuse && ! -e $manifest ]]; fi ;;
  esac
}
run_pass cold "$mode"
before=$(stat -Lc '%i %s %z' "$bin" "/usr/bin/php-config$series")
run_pass warm "$mode"
if [[ $mode == github ]]; then
  before=$(stat -Lc '%i %s %z' "$bin" "/usr/bin/php-config$series")
  # Measure the eligible installer path separately on this same hosted VM.
  run_pass eligible self-hosted
fi
sudo mv "$manifest" "$work/original-manifest"
run_pass missing self-hosted
