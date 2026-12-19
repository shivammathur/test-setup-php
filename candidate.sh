#!/usr/bin/env bash

# Set PHP_BUILDER_TIMINGS to a file for setup-php (which silences stderr),
# or to 1 for stderr. Phases can nest or overlap, so use total for elapsed time.
timed() {
  local phase=$1 start elapsed result=0
  shift
  if [[ ${PHP_BUILDER_TIMINGS:-0} = 0 ]]; then
    "$@"
    return $?
  fi
  start=${EPOCHREALTIME/./}
  "$@" || result=$?
  elapsed=$(( (${EPOCHREALTIME/./} - start) / 1000 ))
  if [[ $PHP_BUILDER_TIMINGS = 1 ]]; then
    printf 'php-builder\t%s\t%d ms\t%d\n' "$phase" "$elapsed" "$result" >&2
  else
    printf 'php-builder\t%s\t%d ms\t%d\n' "$phase" "$elapsed" "$result" >> "$PHP_BUILDER_TIMINGS"
  fi
  return "$result"
}

# Function to print usage help
print_help() {
  cat << HELP > /dev/stdout

Usage: ${0} [--remove] <php-version>

HELP
}

get() {
  mode=$1
  file_path=$2
  shift 2
  links=("$@")
  if [ "$mode" = "-s" ]; then
    sudo curl -sL "${links[0]}"
  else
    for link in "${links[@]}"; do
      # Bound connection attempts without limiting the transfer of large debug builds.
      status_code=$(sudo curl --connect-timeout 6 --retry 2 --retry-delay 1 \
        -w "%{http_code}" -o "$file_path" -sL "$link") || status_code=000
      [ "$status_code" = "200" ] && break
    done
  fi
}

sudo_php_env() {
  if [ "${asan:-}" = "asan" ]; then
    sudo --preserve-env=UBSAN_OPTIONS,USE_ZEND_ALLOC env \
      ASAN_OPTIONS="${ASAN_OPTIONS:-detect_leaks=0}" \
      ZEND_DONT_UNLOAD_MODULES="${ZEND_DONT_UNLOAD_MODULES:-1}" \
      "$@"
  else
    sudo --preserve-env=ASAN_OPTIONS,UBSAN_OPTIONS,ZEND_DONT_UNLOAD_MODULES,USE_ZEND_ALLOC "$@"
  fi
}

set_base_version_id() {
  [[ "$ID" =~ ubuntu|debian ]] && return;
  if ! [ -d "$dist_info_dir" ]; then
    sudo mkdir -p "$dist_info_dir"
    get -q "$dist_info_dir"/os_releases.csv https://raw.githubusercontent.com/shivammathur/setup-php/develop/src/configs/os_releases.csv
  fi
  for base in ubuntu debian; do
    [[ "$ID_LIKE" =~ $base ]] && ID="$base" && VERSION_ID="$(grep -hr -m 1 "$VERSION_CODENAME" /usr/share/distro-info | cut -d ',' -f 1 | cut -d ' ' -f 1)" && break
  done
}

set_base_version_codename() {
  [[ "$ID" =~ ubuntu|debian ]] && return;
  if [[ "$ID_LIKE" =~ ubuntu ]]; then
    [[ -n "$UBUNTU_CODENAME" ]] && VERSION_CODENAME="$UBUNTU_CODENAME" && return;
    [ -e "$upstream_lsb" ] && VERSION_CODENAME=$(grep 'CODENAME' "$upstream_lsb" | cut -d '=' -f 2) && return;
    VERSION_CODENAME=$(grep -E -m1 'deb .*ubuntu.com' "$list_file" | cut -d ' ' -f 3) && VERSION_CODENAME=${VERSION_CODENAME%-*}
  elif [[ "$ID_LIKE" =~ debian ]] || command -v dpkg >/dev/null; then
    ID_LIKE=debian
    [[ -n "$DEBIAN_CODENAME" ]] && VERSION_CODENAME="$DEBIAN_CODENAME" && return;
    update_lists && VERSION_CODENAME=$(apt-cache show tzdata | grep -m 1 Provides | cut -d '-' -f 2)
  fi
}

set_base_version() {
  DIST_ID="$ID"
  if [ -e /tmp/os-release ]; then
    . /tmp/os-release
  else
    set_base_version_codename
    set_base_version_id
    printf "ID=%s\nVERSION_ID=%s\nVERSION_CODENAME=%s\n" "$ID" "$VERSION_ID" "$VERSION_CODENAME" | tee /tmp/os-release >/dev/null 2>&1
  fi
}

update_lists() {
  local options=()
  [[ ${lists_updated:-} != true ]] || return 0
  # Hosted images also configure third-party repositories unrelated to PHP.
  if [[ ${runner:-} = github && -s $list_file ]] && grep -Eq '^deb |^Types: *deb' "$list_file"; then
    options=(-o Dir::Etc::sourcelist="$list_file" -o Dir::Etc::sourceparts=-
             -o APT::Get::List-Cleanup=0 -o Acquire::Languages=none)
  fi
  timed apt-update ${SUDO:+"$SUDO"} apt-get update "${options[@]}" || return 1
  lists_updated=true
}

fix_broken_packages() {
  sudo apt --fix-broken install >/dev/null 2>&1
}

install_packages() {
  local package architecture status native apt_mgr=apt-get runtime=false
  if [[ $1 = --runtime ]]; then
    runtime=true
    shift
  fi
  local -a missing=() apt_install
  local -A installed=()
  native=$(dpkg --print-architecture) || return 1
  while IFS=$'\t' read -r package architecture status; do
    if [[ $status = [ih]'i ' && ( $architecture = "$native" || $architecture = all ) ]]; then
      installed[$package]=1
    fi
  done < <(dpkg-query -W -f='${Package}\t${Architecture}\t${db:Status-Abbrev}\n' -- "$@" 2>/dev/null)
  for package in "$@"; do
    [[ ${installed[$package]:-} ]] || missing+=("$package")
  done

  # A persistent runner may have both packages but still need an upgrade.
  if ! check_brotli_security >/dev/null 2>&1; then
    missing+=(libbrotli1 libbrotli-dev)
  fi
  (( ${#missing[@]} )) || return 0

  command -v apt-fast >/dev/null && apt_mgr=apt-fast
  apt_install=(sudo "$debconf_fix" "$apt_mgr" install -y --no-install-recommends)
  # Avoid unrelated server and util-linux upgrades. php-ubuntu cache builds
  # still need the original hosted dependency resolution.
  if [[ $runner = local || $runtime = true ]]; then
    apt_install+=(-o APT::Get::Upgrade-By-Source-Package=false)
  fi
  # Only the hosted 26.04 amd64 image reliably has usable indexes.
  # Refresh on stale URLs or versions. ARM64 and older images hit 404s.
  if [[ $runtime = true && $runner = github && $ID-$VERSION_ID = ubuntu-26.04 && $native = amd64 ]] &&
      timed apt-cached "${apt_install[@]}" "${missing[@]}" && check_brotli_security; then
    return 0
  fi
  update_lists || return 1
  timed apt-install "${apt_install[@]}" "${missing[@]}" ||
    (timed apt-repair fix_broken_packages && timed apt-retry "${apt_install[@]}" "${missing[@]}")
}

add_prerequisites() {
  local prerequisites=()
  command -v sudo >/dev/null && SUDO=sudo || prerequisites+=('sudo')
  command -v curl >/dev/null || prerequisites+=('curl')
  # zstd is only needed for extraction and can be installed with the dependencies.
  if [ "${#prerequisites[@]}" -gt 0 ]; then
    update_lists || return 1
    ${SUDO} apt-get install -y "${prerequisites[@]}" || return 1
    command -v sudo >/dev/null && SUDO=sudo
  fi
}

add_pear() {
  if ! [ -e /usr/bin/pear ]; then
    sudo curl -o /tmp/pear.phar -sL --retry 3 --retry-delay 1 --retry-all-errors https://raw.githubusercontent.com/pear/pearweb_phars/master/install-pear-nozlib.phar
    sudo_php_env php /tmp/pear.phar && sudo rm -f /tmp/pear.phar
    to_wait=()
    for script in pear pecl; do
      sudo_php_env "$script" channel-update "$script".php.net &
      to_wait+=("$!")
    done
    wait "${to_wait[@]}"
  fi
}

local_deps() {
  local deps
  deps=(apt-transport-https ca-certificates file gnupg jq zstd gcc g++ autoconf firebird-dev freetds-dev libacl1-dev libapparmor-dev libargon2-dev libaspell-dev libavif-dev libbrotli-dev libc-ares-dev libcurl4-openssl-dev libdb-dev libedit-dev libenchant-2-dev libevent-dev libfreetype6-dev libheif-dev libraqm-dev libimagequant-dev libgearman-dev libgomp1 libgpgme-dev libicu-dev libjpeg-dev libkrb5-dev libldap-dev liblmdb-dev liblz4-dev libmagickwand-dev libmaxminddb-dev libmcrypt-dev libmemcached-dev libnghttp2-dev libonig-dev libpng-dev libpq-dev libqdbm-dev librabbitmq-dev librdkafka-dev librrd-dev libsmbclient-dev libsnmp-dev libsodium-dev libsqlite3-dev libssh2-1-dev libssl-dev libtidy-dev libtool libwebp-dev libwrap0-dev libxpm-dev libxml2-dev libxmlrpc-epi-dev libxslt1-dev libyaml-dev libzip-dev libzmq3-dev libzstd-dev make patch php-common shtool snmp systemd tzdata unixodbc-dev uuid-dev)
  install_packages "${deps[@]}"
}

# Keep this check self-contained: release users download only install.sh.
check_brotli_security() {
  local minimum package installed_version architecture
  case "$ID-$VERSION_ID" in
    ubuntu-22.04) minimum=1.0.9-2ubuntu0.1 ;;
    ubuntu-24.04) minimum=1.1.0-2ubuntu0.1 ;;
    ubuntu-26.04) minimum=1.2.0-3ubuntu0.1 ;;
    debian-12) minimum=1.0.9-2+deb12u1 ;;
    debian-13) minimum=1.1.0-2+deb13u1 ;;
    *) return 0 ;;
  esac
  architecture=$(dpkg --print-architecture) || return 1
  for package in libbrotli1 libbrotli-dev; do
    installed_version=$(dpkg-query -W -f='${db:Status-Abbrev}${Version}' "$package:$architecture") || return 1
    [[ $installed_version = [ih]'i '* ]] || return 1
    installed_version=${installed_version:3}
    if ! dpkg --compare-versions "$installed_version" ge "$minimum"; then
      printf 'Error: %s %s is vulnerable to CVE-2026-111497; enable %s-security and install >= %s.\n' \
        "$package" "$installed_version" "$VERSION_CODENAME" "$minimum" >&2
      return 1
    fi
  done
}

github_deps() {
  local deps
  deps=(libavif-dev libevent-dev libfreetype6-dev libgearman-dev libheif-dev libimagequant-dev libjpeg-dev libkrb5-dev libmcrypt-dev libpng-dev libraqm-dev librdkafka-dev librrd-dev libsmbclient-dev libssh2-1-dev libtiff-dev libwebp-dev libxpm-dev zlib1g-dev)
  [ "${asan:-}" != asan ] || deps+=(libmemcachedutil2)
  if [ "$VERSION_ID" = "22.04" ]; then
    deps+=('libxmlrpc-epi-dev')
    [[ "$arch" = "aarch64" || "$arch" = "arm64" ]] && deps+=('unixodbc-dev')
  elif [ "$VERSION_ID" = "24.04" ]; then
    deps+=('unixodbc-dev' 'libmagickcore-dev' 'libxmlrpc-epi-dev')
  elif [ "$VERSION_ID" = "26.04" ]; then
    deps+=('unixodbc-dev' 'libmagickcore-dev' 'libxmlrpc-epi-dev')
  fi
  install_packages "${deps[@]}"
}

# setup-php exports setup_php and handles additional build requirements for
# extensions. Keep the standalone installer and php-ubuntu cache builds intact.
setup_php_deps() {
  local deps suffix=
  deps=(libfreetype6 libheif1 libimagequant0 libkrb5-3 libmcrypt4 libodbc2 libodbcinst2
        libraqm0 librdkafka1 libwebp7 libxpm4 uuid-dev zlib1g-dev)
  case "$ID-$VERSION_ID" in
    ubuntu-22.04) deps+=(libavif13 libtiff5 libsmbclient) ;;
    debian-12)    deps+=(libavif15 libtiff6 libsmbclient) ;;
    ubuntu-24.04|ubuntu-26.04|debian-13)
      suffix=t64
      deps+=(libavif16 libtiff6 libsmbclient0 libheif-plugin-aomdec libheif-plugin-aomenc libheif-plugin-libde265)
      ;;
  esac
  if [[ $ID = ubuntu ]]; then
    deps+=(libjpeg-turbo8)
  else
    deps+=(libjpeg62-turbo)
  fi
  # Keep ImageMagick's extra format handlers previously pulled in by the headers.
  case "$ID-$VERSION_ID" in
    ubuntu-22.04|debian-12) [[ $runner != local ]] || deps+=(libmagickcore-6.q16-6-extra) ;;
    ubuntu-24.04) deps+=(libmagickcore-6.q16-7-extra) ;;
    ubuntu-26.04|debian-13) deps+=(libmagickcore-7.q16-10-extra) ;;
  esac
  deps+=(libevent-2.1-7"$suffix" libgearman8"$suffix" libpng16-16"$suffix" librrd8"$suffix"
         libssh2-1"$suffix" libxmlrpc-epi0"$suffix")
  [[ ${asan:-} != asan ]] || deps+=(libmemcachedutil2"$suffix")

  if [[ $runner = local ]]; then
    deps+=(ca-certificates file gnupg jq zstd gcc g++ autoconf libtool make patch php-common
           pkg-config shtool snmp systemd tzdata libargon2-1 libaspell15 libedit2 libenchant-2-2
           libfbclient2 libgomp1 liblmdb0 liblz4-1 libmaxminddb0 libnghttp2-14 libonig5 libpq5
           librabbitmq4 libsodium23 libsqlite3-0 libsybdb5 libxslt1.1 libyaml-0-2 libzmq5 libzstd1
           libcurl4"$suffix" libdb5.3"$suffix" libmemcached11"$suffix" libqdbm14"$suffix" libsnmp40"$suffix" libssl3"$suffix")
    case "$ID-$VERSION_ID" in
      ubuntu-22.04) deps+=(libicu70 libc-ares2 libldap-2.5-0 libmagickwand-6.q16-6 libzip4 libtidy5deb1 libgpgme11 libxml2) ;;
      debian-12)    deps+=(libicu72 libc-ares2 libldap-2.5-0 libmagickwand-6.q16-6 libzip4 libtidy5deb1 libgpgme11 libxml2) ;;
      ubuntu-24.04) deps+=(libicu74 libcares2 libldap2 libmagickwand-6.q16-7t64 libzip4t64 libtidy5deb1 libgpgme11t64 libxml2) ;;
      debian-13)    deps+=(libicu76 libcares2 libldap2 libmagickwand-7.q16-10 libzip5 libtidy58 libgpgme11t64 libxml2) ;;
      ubuntu-26.04) deps+=(libicu78 libcares2 libldap2 libmagickwand-7.q16-10 libzip5 libtidy58 libgpgme45 libxml2-16) ;;
    esac
  fi
  install_packages --runtime "${deps[@]}"
}

switch_version() {
  sudo update-alternatives --install /usr/lib/libphp"${version/%.*}".so libphp"${version/%.*}" /usr/lib/libphp"$version".so "${version/./}" && sudo ldconfig
  sudo update-alternatives --install /usr/lib/cgi-bin/php php-cgi-bin /usr/lib/cgi-bin/php"$version" "${version/./}"
  sudo update-alternatives --install /usr/sbin/php-fpm php-fpm /usr/sbin/php-fpm"$version" "${version/./}"
  sudo update-alternatives --set php-cgi-bin /usr/lib/cgi-bin/php"$version"
  sudo update-alternatives --set php-fpm /usr/sbin/php-fpm"$version"
  to_wait_arr=()
  for tool in phar phar.phar php-config phpize php php-cgi phpdbg; do
    (
      sudo update-alternatives --install /usr/bin/"$tool" "$tool" /usr/bin/"$tool$version" "${version/./}" \
                               --slave /usr/share/man/man1/"$tool".1 "$tool".1 /usr/share/man/man1/"$tool$version".1
      sudo update-alternatives --set "$tool" /usr/bin/"$tool$version"
    ) &
    to_wait_arr+=( $! )
  done
  wait "${to_wait_arr[@]}"
}

relocate_build() {
  build_dir=$1
  if [ -d "$build_dir"/lib ] && [ -h /lib ]; then
    sudo cp -rf "$build_dir"/lib/* "$build_dir"/usr/lib/
    sudo rm -rf "${build_dir:?}"/lib
  fi
  sudo cp -rf "$build_dir"/* /
}

extract_build() {
  tar_file=$1
  build_dir=$2
  if [[ "$DIST_ID" =~ ubuntu|debian ]]; then
    sudo tar -I zstd -xf "/tmp/$tar_file" -C / --no-same-owner
  else
    sudo tar -I zstd -xf "/tmp/$tar_file" -C "$build_dir" --no-same-owner
    relocate_build "$build_dir"
  fi
}

cleanup_apache_asan() {
  if [ -L /etc/apache2/php-asan-envvars ] &&
     { [ "$(readlink /etc/apache2/php-asan-envvars 2>/dev/null)" = "/etc/php/$version/apache2/asan-envvars" ] || [ ! -e /etc/apache2/php-asan-envvars ]; }; then
    sudo rm -f /etc/apache2/php-asan-envvars
    command -v a2disconf >/dev/null 2>&1 && sudo a2disconf php-asan-env >/dev/null 2>&1 || true
  fi
}

install() {
  local deps_fn=github_deps deps_pid fetch_status=0
  DIST_ID="$ID"
  arch="$(arch)"
  [[ "$arch" = "aarch64" || "$arch" = "arm64" ]] && ARCH_SUFFIX='_arm64' || ARCH_SUFFIX=''
  if [ "$1" != "github" ]; then
    timed prerequisites add_prerequisites || return 1
    set_base_version
    deps_fn=local_deps
  fi
  # Keep build headers for explicitly versioned or source extensions and dev tools.
  if [[ -n ${setup_php:-} && ${PHP_BUILDER_DEPS:-runtime} = runtime &&
        ${INPUT_EXTENSIONS:-} != *-* && ! ${INPUT_TOOLS:-} =~ (phpize|php-config|pecl) ]]; then
    case "$ID-$VERSION_ID" in
      ubuntu-22.04|ubuntu-24.04|ubuntu-26.04|debian-12|debian-13) deps_fn=setup_php_deps ;;
    esac
  fi
  timed dependencies "$deps_fn" &
  deps_pid=$!
  tar_file="php_$version$PHP_PKG_SUFFIX+$ID$VERSION_ID$ARCH_SUFFIX.tar.zst"
  timed download get -q "/tmp/$tar_file" "https://github.com/shivammathur/php-builder/releases/download/$version/$tar_file" || fetch_status=$?
  # Finish package installation before extracting patched library overlays.
  wait "$deps_pid" || return 1
  (( fetch_status == 0 )) || return 1
  timed brotli check_brotli_security || return 1
  sudo rm -rf /etc/php/"$version" /tmp/php"$version"
  [ "${asan:-}" = "asan" ] || cleanup_apache_asan
  sudo mkdir -m 777 -p /tmp/php"$version" /var/run /run/php /lib/systemd/system /usr/lib/tmpfiles.d /etc/apache2/mods-available /etc/apache2/conf-available /etc/apache2/sites-available /etc/nginx/sites-available /usr/lib/apache2/modules
  timed extract extract_build "$tar_file" /tmp/php"$version" || return 1
  . /etc/os-release
}

configure() {
  if [ "$runner" = "github" ]; then
    sudo rm -f "$pecl_file"
    pecl_file="/etc/php/$version/cli/conf.d/99-pecl.ini"
    sudo touch "$pecl_file"
    for sapi in $(php-config"$version" --php-sapis | sed -E -e 's/cli |handler//g'); do
      sudo ln -sf "$pecl_file" /etc/php/"$version"/"$sapi"/conf.d/99-pecl.ini
    done
  fi
  sudo chmod 777 "$pecl_file"
  for pear_scope in system user; do
    sudo_php_env pear config-set php_ini "$pecl_file" "$pear_scope"
  done
  echo '' | sudo tee /tmp/pecl_config >/dev/null 2>&1
  timed fpm configure_fpm
}

configure_fpm() {
  local pidfile="/run/php/php$version-fpm.pid" attempt
  if [ -d /run/systemd/system ]; then
    # Enabling the unit also reloads the service manager.
    sudo systemctl enable php"$version"-fpm 2>/dev/null || sudo systemctl daemon-reload 2>/dev/null || true
  elif [[ -s $pidfile ]] && sudo start-stop-daemon --stop --quiet --signal QUIT \
      --pidfile "$pidfile" --name "php-fpm$version"; then
    # In containers PID 1 may never reap the old master. Let FPM remove its
    # pidfile before the init script starts its 15-second PID-based retry loop.
    for ((attempt=0; attempt<20; attempt++)); do
      [[ -s $pidfile ]] || break
      sleep 0.05
    done
  fi
  sudo service php"$version"-fpm restart || true
}

get_api_version_from_repo() {
  php_header="https://raw.githubusercontent.com/php/php-src/PHP-$version/main/php.h"
  status_code=$(curl -sSL -o /tmp/php.h -w "%{http_code}" "$php_header")
  if [ "$status_code" != "200" ]; then
    curl -sL "${php_header/PHP-$version/master}" | grep "PHP_API_VERSION" | cut -d' ' -f 3
  else
    grep "PHP_API_VERSION" /tmp/php.h | cut -d' ' -f 3
  fi
}

remove() {
  if ! [ -e /usr/bin/php"${version:?}" ]; then
    echo "Error: PHP $version is not installed"
    return 1;
  else
    phpapi="$(get_api_version_from_repo)"
  fi
  command -v sudo >/dev/null || (update_lists && apt-get install -y sudo)
  if [ -e /etc/init.d/php"$version"-fpm ]; then
    sudo service php"$version"-fpm stop || true
    if [ -d /run/systemd/system ]; then
      sudo systemctl disable php"$version"-fpm
      sudo systemctl daemon-reload
      sudo systemctl reset-failed
    fi
  fi
  [ -e /usr/lib/libphp"$version".so ] && sudo update-alternatives --remove libphp"${version/%.*}" /usr/lib/libphp"$version".so && sudo ldconfig
  [ -e /usr/lib/cgi-bin/php"$version" ] && sudo update-alternatives --remove php-cgi-bin /usr/lib/cgi-bin/php"$version"
  [ -e /usr/sbin/php-fpm"$version" ] && sudo update-alternatives --remove php-fpm /usr/sbin/php-fpm"$version"
  for tool in phar phar.phar php-config phpize php php-cgi phpdbg; do
    if [ -e /usr/bin/"$tool$version" ]; then
      sudo update-alternatives --remove "$tool" /usr/bin/"$tool$version"
      sudo rm -f /usr/bin/"$tool$version"
    fi
  done
  cleanup_apache_asan
  sudo find /etc /usr/share/man -name "php$version*" -delete
  sudo rm -rf /lib/systemd/system/php"$version"-fpm.service \
              /usr/lib/systemd/system/php"$version"-fpm.service \
              /etc/logrotate.d/php"$version"-fpm \
              /etc/php/"$version" \
              /usr/include/php/"$phpapi" \
              /usr/lib/libphp"$version".so \
              /usr/lib/apache2/modules/libphp"$version".so \
              /usr/lib/cgi-bin/php"$version" \
              /usr/lib/php/php"$version"-fpm-reopenlogs \
              /usr/lib/php/"$version" \
              /usr/lib/php/"${phpapi:?}"{,-asan,-zts-asan} \
              /usr/lib/tmpfiles.d/php"$version"-fpm.conf \
              /usr/lib/libphp"$version".so \
              /usr/sbin/php-fpm"$version" \
              /usr/share/php/"$version"
  return 0;
}

# avoid running without arguments
if [[ "${#}" -eq 0 ]]; then
  print_help
  exit 0;
fi

if [[ "$1" =~ remove ]]; then
  version=$2
  remove
  exit $?
elif [[ "$2" =~ remove ]]; then
  version=$1
  remove
  exit $?
fi

for arg in "$@"; do
  if [[ "$arg" =~ ^[0-9]+\.[0-9]+$ ]]; then
    version="$arg"
  elif [[ "$arg" =~ local|self-hosted ]]; then
    runner="local"
  elif [[ "$arg" =~ github ]]; then
    runner="github"
  elif [[ "$arg" =~ release|debug ]]; then
    debug="$arg"
  elif [[ "$arg" =~ nts|zts ]]; then
    build="$arg"
  elif [[ "$arg" =~ asan ]]; then
    asan="asan"
  fi
done

[[ -z "$version" ]] && version=8.1
[[ -z "$runner" ]] && runner=local
[[ -z "$debug" ]] && debug=release
[[ -z "$build" ]] && build=nts

if ! [[ $version =~ ^(5\.6|7\.[0-4]|8\.[0-7])$ ]]; then
  echo "Version $version is not supported";
  exit 1;
fi

if [ "${asan:-}" = "asan" ] && [ "${version%%.*}" -lt 8 ]; then
  echo "ASAN builds require PHP 8.0 or newer" >&2
  exit 1
fi

PHP_PKG_SUFFIX=
if [ "${build:?}" = "zts" ]; then
  PHP_PKG_SUFFIX="-zts"
fi
if [ "${asan:-}" = "asan" ]; then
  PHP_PKG_SUFFIX="$PHP_PKG_SUFFIX-asan"
fi
if [ "$debug" = "debug" ] && [ "${asan:-}" != "asan" ]; then
  PHP_PKG_SUFFIX="$PHP_PKG_SUFFIX-dbgsym"
fi
. /etc/os-release
pecl_file="/etc/php/$version/mods-available/pecl.ini"
debconf_fix='DEBIAN_FRONTEND=noninteractive'
list_dir='/etc/apt/sources.list.d'
list_file="$list_dir/$ID.sources"
[ -e "$list_file" ] || list_file='/etc/apt/sources.list'
upstream_lsb='/etc/upstream-release/lsb-release'
dist_info_dir='/usr/share/distro-info'
command -v sudo >/dev/null && SUDO=sudo || SUDO=
main() {
  install "$runner" || return 1
  timed alternatives switch_version
  timed pear add_pear
  timed configure configure
}
timed total main
