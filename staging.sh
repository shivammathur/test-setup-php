#!/usr/bin/env bash

get() {
  if [ -n "$1" ]; then
    curl -fsSL "$1"
  else
    cat /tmp/"$tar_file"
  fi
}

exchange_files() {
  sudo python3 -IS - "$1" <<'PY'
import ctypes, os, stat, subprocess, sys

stage = os.fsencode(sys.argv[1])
renameat2 = ctypes.CDLL(None, use_errno=True).renameat2
AT_FDCWD, NOREPLACE, EXCHANGE = -100, 1, 2
moves, applied, mounts = [], [], []

def rename(src, dst, flags):
    if renameat2(AT_FDCWD, src, AT_FDCWD, dst, flags):
        err = ctypes.get_errno()
        raise OSError(err, os.strerror(err), dst)

def plan(src, dst):
    if dst == b'/var/lib/dpkg':
        subprocess.run(['cp', '--remove-destination', '/var/lib/dpkg/status',
                        os.path.join(src, b'status-orig')], check=True)
    if dst == b'/var/lib/apt/lists':
        # Keep stale lists in the staging tree until the install succeeds.
        for name in os.listdir(dst):
            backup = os.path.join(src, name)
            if b'ondrej' in name and not os.path.lexists(backup):
                moves.append((os.path.join(dst, name), backup, NOREPLACE))

    # Merge existing directories, but move new subtrees as a unit.
    with os.scandir(src) as entries:
        for entry in entries:
            path = entry.path
            target = os.path.join(dst, entry.name)
            try:
                current = os.lstat(target)
            except FileNotFoundError:
                moves.append((path, target, NOREPLACE))
                continue
            directory = entry.is_dir(follow_symlinks=False)
            if directory != stat.S_ISDIR(current.st_mode):
                raise RuntimeError(f"Conflicting directory or symlink: {target}")
            if not directory:
                moves.append((path, target, EXCHANGE))
                continue
            # Exchanges cannot cross filesystems, notably /run.
            if current.st_dev != entry.stat().st_dev:
                tmp = os.path.join(target, os.path.basename(stage))
                os.mkdir(tmp, 0o700)
                mounts.append(tmp)
                path = os.path.join(tmp, b'tree')
                subprocess.run(['mv', '-T', entry.path, path], check=True)
            plan(path, target)

try:
    for required in (b'/var/lib/dpkg/status-diff', b'/usr/sbin/merge_status'):
        if not os.path.isfile(stage + required):
            raise RuntimeError(f"Missing archive entry: {required}")
    plan(stage, b'/')
    for move in moves:
        rename(*move)
        applied.append(move)
except BaseException:
    try:
        for src, dst, flags in reversed(applied):
            rename(dst, src, flags)
    except BaseException:
        print("Rollback failed. Preserving", stage, mounts, file=sys.stderr)
        mounts.clear()
        sys.exit(75)
    raise
finally:
    for tmp in mounts:
        subprocess.run(['rm', '-rf', '--', tmp], check=True)
PY
}

install() {
  local -
  set -o pipefail
  # Cache workflows remove the URL list and supply the archive in /tmp.
  local link links=("")
  links=("https://github.com/shivammathur/php-ubuntu/releases/download/builds/$tar_file" "https://artifacts.php-ubuntu.setup-php.com/$tar_file" "https://artifacts.setup-php.com/php-ubuntu/$tar_file" "https://dl.cloudsmith.io/public/shivammathur/php-ubuntu/raw/files/$tar_file")
  for link in "${links[@]}"; do
    stage=$(sudo mktemp -d /.php-ubuntu.XXXXXXXXXX) || exit 1
    trap 'sudo rm -rf -- "$stage"' EXIT
    if get "$link" | sudo tar -I zstd -b 256 -xf - -C "$stage" --exclude=var/lib/dpkg/status; then
      exchange_files "$stage" || {
        [ "$?" = 75 ] && trap - EXIT
        exit 1
      }
      trap - EXIT
      sudo rm -rf -- "$stage" &
      cleanup_pid=$!
      return 0
    fi
    sudo rm -rf -- "$stage" || exit 1
    trap - EXIT
  done
  return 1
}

merge_status() {
  sudo LC_ALL=C.UTF-8 python3 /usr/sbin/merge_status &&
    sudo mv /var/lib/dpkg/status-orig /var/lib/dpkg/status &&
    sudo rm -f /usr/sbin/merge_status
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
  # Check installed dependencies without rebuilding the repository package caches.
  # Repairs still use the runner's sources and caches below.
  if ! sudo apt-get check -o Dir::Etc::sourcelist=/dev/null -o Dir::Etc::sourceparts=- \
    -o Dir::Cache::pkgcache= -o Dir::Cache::srcpkgcache= 2>/dev/null; then
    # Let FPM finish starting before a repair can change its packages.
    wait "$service_pid"
    sudo apt --fix-broken install -y || (sudo apt-get update && sudo apt --fix-broken install -y)
  fi
}

fix_list() {
  ppa_list="/etc/apt/sources.list.d/ondrej-ubuntu-php-$VERSION_CODENAME"
  if [[ -e "$ppa_list.sources" && -e "$ppa_list.list" ]]; then
    [ -e "/etc/apt/sources.list.d/ubuntu.sources" ] && sudo rm "$ppa_list.list" || sudo rm "$ppa_list.sources"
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
. /etc/os-release
version=$1
builds=${2:-release}
ts=${3:-nts}
[ "${builds:?}" = "debug" ] && PHP_PKG_SUFFIX=-dbgsym
arch="$(arch)"
[[ "$arch" = "aarch64" || "$arch" = "arm64" ]] && ARCH_SUFFIX='_arm64' || ARCH_SUFFIX=''
tar_file=php_"$version-$ts$PHP_PKG_SUFFIX"+ubuntu"$VERSION_ID$ARCH_SUFFIX".tar.zst
install || exit 1
# Set up FPM while merging the package database and checking dependencies.
(
  fix_alternatives
  fix_service
) &
service_pid=$!
merge_status || { wait; exit 1; }
fix_list
fix_packages
wait "$service_pid" "$cleanup_pid" || exit 1
fix_redis_linking
