#!/usr/bin/env bash

stage_install() (
  set -o pipefail
  local root=$1 link stage
  shift
  for link in "$@"; do
    stage=$(sudo mktemp -d "${root%/}/.php-ubuntu.XXXXXXXXXX") || exit 1
    trap 'sudo rm -rf -- "$stage"' EXIT
    if sudo curl -fsSL "$link" | sudo tar -I zstd -b 256 -xf - -C "$stage" --exclude=var/lib/dpkg/status; then
      sudo python3 -IS - "$stage" "$root" <<'PY'
import ctypes, os, stat, sys

stage, root = sys.argv[1:]
moves = []
scratch = []
renameat2 = ctypes.CDLL(None, use_errno=True).renameat2
NOREPLACE, EXCHANGE = 1, 2

def rename(src, dst, flags):
    if renameat2(-100, src, -100, dst, flags):
        err = ctypes.get_errno()
        raise OSError(err, os.strerror(err), dst)

def run(exe, *args):
    if os.spawnv(os.P_WAIT, '/usr/bin/' + exe, [exe, *args]) != 0:
        raise RuntimeError(exe + " failed")

def plan(src, dst):
    with os.scandir(src) as entries:
        for item in entries:
            path = item.path
            target = os.path.join(dst, item.name)
            try:
                current = os.lstat(target)
            except FileNotFoundError:
                moves.append((os.fsencode(path), os.fsencode(target), NOREPLACE))
                continue
            directory = item.is_dir(follow_symlinks=False)
            if directory != stat.S_ISDIR(current.st_mode):
                raise RuntimeError("Conflicting directory or symlink: " + target)
            if not directory:
                moves.append((os.fsencode(path), os.fsencode(target), EXCHANGE))
                continue
            if current.st_dev != item.stat(follow_symlinks=False).st_dev:
                # Prepare /run (and any other mounts) on its destination device.
                temp = os.path.join(target, os.path.basename(stage))
                os.mkdir(temp, 0o700)
                scratch.append(temp)
                local = os.path.join(temp, "tree")
                run("mv", "-T", "--", path, local)
                path = local
            plan(path, target)

applied = []
keep = False
try:
    status = "var/lib/dpkg/status"
    run("cp", "--remove-destination", "--", os.path.join(root, status), os.path.join(stage, status + "-orig"))
    plan(stage, root)
    lists = os.path.join(root, "var/lib/apt/lists")
    if os.path.isdir(lists):
        for name in os.listdir(lists):
            if "ondrej" in name:
                old = os.fsencode(os.path.join(lists, name))
                if not any(t == old for s,t,f in moves):
                    backup = os.path.join(stage, ".old-list-" + os.urandom(8).hex())
                    moves.append((old, os.fsencode(backup), NOREPLACE))
    for entry in moves:
        rename(*entry)
        applied.append(entry)
    print("PLACEMENT", len(moves), len(scratch))
except BaseException:
    try:
        for src, dst, flags in reversed(applied):
            rename(dst, src, flags)
    except BaseException:
        keep = True
        print("Rollback failed. Preserving", stage, scratch, file=sys.stderr)
        sys.exit(75)
    print("ROLLED_BACK", len(applied), file=sys.stderr)
    raise
finally:
    if not keep:
        for tmp in scratch:
            run("rm", "-rf", "--", tmp)
PY
      rc=$?
      if [[ $rc = 75 ]]; then trap - EXIT; fi
      if [[ $rc = 0 && "${defer_cleanup:-no}" = yes ]]; then
        printf '%s\n' "$stage" >&3
        trap - EXIT
      fi
      exit "$rc"
    fi
    sudo rm -rf -- "$stage" || exit 1
    trap - EXIT
  done
  exit 1
)

install() {
  local stage
  stage=$(defer_cleanup=yes stage_install / "https://github.com/shivammathur/php-ubuntu/releases/download/builds/$tar_file" "https://artifacts.php-ubuntu.setup-php.com/$tar_file" "https://artifacts.setup-php.com/php-ubuntu/$tar_file" "https://dl.cloudsmith.io/public/shivammathur/php-ubuntu/raw/files/$tar_file" 3>&1 >&2) || exit 1
  sudo rm -rf -- "$stage" &
  cleanup_pid=$!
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
wait "$service_pid"
wait "$cleanup_pid" || exit 1
fix_redis_linking
