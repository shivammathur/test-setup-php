#!/usr/bin/env bash

get() {
  local file_path=$1 link status_code
  shift
  for link in "$@"; do
    if status_code=$(sudo curl -sSL --connect-timeout 10 -w "%{http_code}" -o "$file_path" "$link") &&
      [[ "$status_code" = 200 && -s "$file_path" ]]; then
      return 0
    fi
  done
  echo "Failed to download $tar_file from all mirrors" >&2
  return 1
}

install() {
  local archive="${PHP_UBUNTU_ARCHIVE_DIR:-/tmp}/$tar_file"
  if [ -n "${PHP_UBUNTU_ARCHIVE_DIR:-}" ]; then
    [ -s "$archive" ] || { echo "Missing PHP archive: $archive" >&2; return 1; }
  else
    get "$archive" \
      "https://github.com/shivammathur/php-ubuntu/releases/download/builds/$tar_file" \
      "https://artifacts.php-ubuntu.setup-php.com/$tar_file" \
      "https://artifacts.setup-php.com/php-ubuntu/$tar_file" \
      "https://dl.cloudsmith.io/public/shivammathur/php-ubuntu/raw/files/$tar_file" || return 1
  fi

  # Keep the runner's live database intact until the status merge succeeds.
  sudo rm -rf /var/lib/apt/lists/*ondrej* || return 1
  sudo tar -I zstd -xf "$archive" -C / \
    --exclude=var/lib/dpkg/status --exclude=var/lib/dpkg/status-orig || return 1
  sudo cp /var/lib/dpkg/status /var/lib/dpkg/status-orig || return 1
  sudo LC_ALL=C.UTF-8 python3 /usr/sbin/merge_status || return 1
  sudo rm -f /usr/sbin/merge_status || return 1
  sudo mv /var/lib/dpkg/status-orig /var/lib/dpkg/status
}

fix_service() {
  local unit="php$version-fpm.service" loaded
  # systemd reads new units from disk on first start. Cached units may have
  # stale settings even when older systemd versions report no reload needed.
  if loaded=$(systemctl list-units --all --no-legend "$unit" 2>/dev/null) &&
    [ -z "$loaded" ] && sudo systemctl start "$unit" 2>/dev/null; then
    return 0
  fi
  # Reinstalling replaces a running FPM socket with the archive's placeholder.
  sudo systemctl daemon-reload 2>/dev/null || true
  sudo systemctl restart "$unit" 2>/dev/null || true
}

fix_packages() {
  [ "${PHP_UBUNTU_SKIP_PACKAGE_REPAIR:-false}" = true ] && return 0
  # Check installed dependencies without rebuilding the repository package caches.
  # Repairs still use the runner's sources and caches below.
  if ! sudo apt-get check -o Dir::Etc::sourcelist=/dev/null -o Dir::Etc::sourceparts=- \
    -o Dir::Cache::pkgcache= -o Dir::Cache::srcpkgcache= 2>/dev/null; then
    sudo apt --fix-broken install -y || (sudo apt-get update && sudo apt --fix-broken install -y)
  fi
}

fix_list() {
  ppa_list="/etc/apt/sources.list.d/ondrej-ubuntu-php-$VERSION_CODENAME"
  if [[ -e "$ppa_list.sources" && -e "$ppa_list.list" ]]; then
    if [ -e "/etc/apt/sources.list.d/ubuntu.sources" ]; then
      sudo rm "$ppa_list.list"
    else
      sudo rm "$ppa_list.sources"
    fi
  fi
  if [ "$builds" = "debug" ]; then
    list="$(grep -lr "ondrej/php" /etc/apt/sources.list.d 2>/dev/null | head -n 1)"
    [ -n "$list" ] && sudo apt-get update -o Dir::Etc::sourcelist="$list" -o Dir::Etc::sourceparts="-" -o APT::Get::List-Cleanup="0"
  fi
}

fix_alternatives() {
  to_wait=()
  sudo update-alternatives --force --install /usr/lib/cgi-bin/php php-cgi-bin /usr/lib/cgi-bin/php"$version" "${version/./}" & to_wait+=($!)
  sudo update-alternatives --force --install /usr/sbin/php-fpm php-fpm /usr/sbin/php-fpm"$version" "${version/./}" & to_wait+=($!)
  sudo update-alternatives --force --install /run/php/php-fpm.sock php-fpm.sock /run/php/php"$version"-fpm.sock "${version/./}" & to_wait+=($!)
  for tool in phpize php-config phpdbg php-cgi php phar.phar phar; do
    sudo update-alternatives --force --install /usr/bin/"$tool" "$tool" /usr/bin/"$tool$version" "${version/./}" \
                             --slave /usr/share/man/man1/"$tool".1.gz "$tool".1.gz /usr/share/man/man1/"$tool$version".1.gz &
    to_wait+=($!)
  done
  wait "${to_wait[@]}"
}

fix_redis_linking() {
  echo -e "; priority=25\nextension=redis.so" | sudo tee /etc/php/"$version"/mods-available/redis.ini
  [ "$(find /etc/php/"$version" -name "25-redis.ini" | wc -l)" -gt 0 ] && sudo find /etc/php/"$version" -name "20-redis.ini" -delete || true
}

export DEBIAN_FRONTEND=noninteractive
# shellcheck source=/dev/null
. /etc/os-release
version=$1
builds=${2:-release}
ts=${3:-nts}
[ "${builds:?}" = "debug" ] && PHP_PKG_SUFFIX=-dbgsym
arch="$(arch)"
[[ "$arch" = "aarch64" || "$arch" = "arm64" ]] && ARCH_SUFFIX='_arm64' || ARCH_SUFFIX=''
tar_file=php_"$version-$ts$PHP_PKG_SUFFIX"+ubuntu"$VERSION_ID$ARCH_SUFFIX".tar.zst
install || exit 1
fix_alternatives &
alternatives_pid=$!
fix_redis_linking
fix_list
wait "$alternatives_pid"
fix_service
fix_packages
