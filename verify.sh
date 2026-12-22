#!/usr/bin/env bash
set -euo pipefail
trap 'echo "Failed at $LINENO while running $BASH_COMMAND" >&2' ERR
trace=/tmp/installer.trace
manifest=/etc/php/$SERIES/.php-builder-manifest
commit_file=/etc/php/$SERIES/COMMIT
suffix=''
if [[ $BUILD = zts ]]; then suffix=-zts; fi
if [[ $FLAVOR = asan ]]; then suffix+=-asan; fi
pkg=$suffix
if [[ $FLAVOR = debug ]]; then pkg+=-dbgsym; fi
# shellcheck source=/dev/null
platform="ubuntu$(. /etc/os-release && echo "$VERSION_ID")"
if [[ $(arch) = aarch64 ]]; then platform+=_arm64; fi
expected=$(sed -n "s/^  \\[$SERIES\\]=//p" candidate/install.sh)
commit=
if [[ $SERIES = 8.7 ]]; then
  read -r expected commit < <(awk -v key="$SERIES$suffix+$platform" '$1 == key {print $2, $3}' candidate/php8.7.manifest)
  [[ $commit =~ ^[0-9a-f]{40}$ && $(<"$commit_file") = "$commit" ]]
fi
cmp candidate/install.sh /tmp/install.sh
if [[ $1 = repeat ]]; then grep -Fq '+ check_php_manifest' "$trace"; fi
[[ $(php-config --version) = "$expected" ]]
ext=$(php-config --extension-dir)
[[ $ext =~ ^/usr/lib/php/[0-9]+"$suffix"$ && -d $ext ]]
[[ $(php -n -r 'echo PHP_VERSION," ",PHP_EXTENSION_DIR, PHP_ZTS ? " zts" : " nts";') = "$expected $ext $BUILD" ]]
php -v
if [[ $FLAVOR = debug ]]; then
  id=$(readelf -n "/usr/bin/php$SERIES" | awk '/Build ID:/ {print $3}')
  [[ $id =~ ^[0-9a-f]{40}$ && -s /usr/lib/debug/.build-id/${id:0:2}/${id:2}.debug ]]
fi
if [[ $ISSUE = true ]]; then
  sha256sum -c /tmp/before.sha256
  # shellcheck disable=SC2016
  php -r 'foreach(["xml","gd","imagick","curl","mysqli","pdo_mysql","bcmath","mbstring"] as $mod) if (!extension_loaded($mod)) exit(1); if (extension_loaded("pcov") || extension_loaded("xdebug")) exit(1);'
  composer --version
fi
head -1 "$manifest"
line="$expected$pkg${commit:+ $commit}"
grep -Fxq "$line" "$manifest"
unchanged() {
  if grep -Eq '^\++ (.*apt-get |get -q |extract_build|switch_version|configure$)' "$trace"; then
    echo 'Unnecessary install or package download' >&2
    exit 1
  fi
}
identity() {
  stat -Lc '%i %s %z' "/usr/bin/php$SERIES" "/usr/bin/php-config$SERIES" "$manifest"
}
if [[ $1 = first ]]; then
  if [[ $ISSUE = true ]]; then
    unchanged
  else
    grep -Fq "+ extract_build php_$SERIES$pkg+$platform.tar.zst" "$trace"
    if [[ -f /tmp/packaged.manifest ]]; then
      cmp /tmp/packaged.manifest "$manifest"
      if grep -Fq '+ record_php_manifest' "$trace"; then exit 1; fi
      if grep -Fq 'sudo /usr/bin/install -m 0644 /dev/stdin' "$trace"; then exit 1; fi
      echo 'Installer kept the packaged manifest'
    else
      grep -Fq '+ record_php_manifest' "$trace"
    fi
  fi
  identity > /tmp/first.identity
  cp "$manifest" /tmp/known.manifest
  : > "$trace"
  exit 0
fi

unchanged
if grep -Fq '+ record_php_manifest' "$trace"; then exit 1; fi
identity | cmp /tmp/first.identity -
echo 'Repeated setup-php reused the manifest and the original runtime'
export setup_php=https://setup-php.com update=true
args=(self-hosted "$SERIES" release "$BUILD")
if [[ $FLAVOR = asan ]]; then args+=(asan); fi
if [[ $FLAVOR = debug ]]; then args[2]=debug; fi
run_installer() {
  : > "$trace"
  BASH_ENV=/tmp/trace-installer bash /tmp/install.sh "${args[@]}"
}
sudo rm "$manifest"
run_installer
unchanged
grep -Fq '+ record_php_manifest' "$trace"
cmp /tmp/known.manifest "$manifest"
echo 'php-config fallback recreated the original manifest'
start=$(date +%s%N)
run_installer
elapsed=$(( ($(date +%s%N) - start) / 1000000 ))
unchanged
if grep -Fq '+ record_php_manifest' "$trace"; then exit 1; fi
echo "$expected $BUILD $FLAVOR $platform reused in ${elapsed}ms" | tee -a "$GITHUB_STEP_SUMMARY"

# Stop at the real install boundary for negative cases.
sed -e '/^    setup_php_deps &/i\    exit 42' /tmp/install.sh > /tmp/decision.sh
reject() {
  local status=0
  bash /tmp/decision.sh "$@" || status=$?
  [[ $status = 42 ]]
}
other=zts
if [[ $BUILD = zts ]]; then other=nts; fi
reject "${args[@]:0:3}" "$other" "${args[@]:4}"
if [[ $FLAVOR = debug || $FLAVOR = asan ]]; then
  reject self-hosted "$SERIES" release "$BUILD"
else
  reject self-hosted "$SERIES" debug "$BUILD"
  if [[ $SERIES = 8.* ]]; then reject self-hosted "$SERIES" release "$BUILD" asan; fi
fi
if [[ $SERIES = 8.7 ]]; then
  printf '%040d\n' 0 | sudo tee "$commit_file" >/dev/null
else
  sudo sed -i '1s/^[^ ]*/0.0.0/' "$manifest"
fi
reject "${args[@]}"
echo 'Mismatched variants and stale release metadata rejected'
if [[ $BUILD = nts && $FLAVOR = release && $(arch) = x86_64 && ( $SERIES = 8.4 || $SERIES = 8.7 ) ]]; then
  run_installer
  grep -Fq '+ extract_build ' "$trace"
  grep -Fxq "$line" "$manifest"
  if [[ $SERIES = 8.7 ]]; then [[ $(<"$commit_file") = "$commit" ]]; fi
  run_installer
  unchanged
  echo 'Stale installation repaired and reused'
fi
