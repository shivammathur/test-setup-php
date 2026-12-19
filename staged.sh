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
import errno, os, stat, sys

stage, root = sys.argv[1:]
moves = []

# Merge only existing directories. Move new subtrees as a unit.
def plan(src, dst):
    with os.scandir(src) as entries:
        for item in entries:
            target = os.path.join(dst, item.name)
            try:
                mode = os.lstat(target).st_mode
            except FileNotFoundError:
                moves.append((item.path, target))
                continue
            directory = item.is_dir(follow_symlinks=False)
            if directory != stat.S_ISDIR(mode):
                raise RuntimeError("Conflicting directory or symlink: " + target)
            if directory:
                plan(item.path, target)
            else:
                moves.append((item.path, target))

def run(exe, *args):
    if os.spawnv(os.P_WAIT, '/usr/bin/' + exe, [exe, *args]) != 0:
        raise RuntimeError(exe + " failed")

plan(stage, root)
status = os.path.join(root, "var/lib/dpkg/status")
run("cp", "--", status, status + "-orig")
lists = os.path.join(root, "var/lib/apt/lists")
if os.path.isdir(lists):
    for name in os.listdir(lists):
        if "ondrej" in name:
            os.unlink(os.path.join(lists, name))

cross = 0
for src, dst in moves:
    try:
        os.replace(src, dst)
    except OSError as e:
        if e.errno != errno.EXDEV:
            raise
        # /run is commonly a separate tmpfs. Never follow the target symlink.
        run("mv", "-fT", "--", src, dst)
        cross += 1
print("PLACEMENT", len(moves), cross)
PY
      exit $?
    fi
    sudo rm -rf -- "$stage" || exit 1
    trap - EXIT
  done
  exit 1
)

install() {
  stage_install / "https://github.com/shivammathur/php-ubuntu/releases/download/builds/$tar_file" "https://artifacts.php-ubuntu.setup-php.com/$tar_file" "https://artifacts.setup-php.com/php-ubuntu/$tar_file" "https://dl.cloudsmith.io/public/shivammathur/php-ubuntu/raw/files/$tar_file"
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
    wait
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
merge_status || { wait; exit 1; }
fix_list
fix_packages
wait
fix_redis_linking
