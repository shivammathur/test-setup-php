set -eo pipefail
scripts=action/src/scripts
if [[ $VERBOSE_MODE == true ]]; then
  dirs=(action/src-verbose-*/scripts)
  scripts=${dirs[0]}
fi
test -f "$scripts/linux.sh"
source <(sed '/^# Variables$/,$d' "$scripts/linux.sh")
source "$scripts/tools/ppa.sh"
export ID=ubuntu
export apt_install=install_probe
install_probe() {
  echo "install attempt"
  echo install >> "$log"
  if [[ -z "$retry" ]]; then retry=yes; return 1; fi
}
sudo() {
  echo "$1 $2" >> "$log"
  echo "Retry output from $1 $2"
  echo "Retry diagnostics" >&2
  if [[ $2 = update && $update_status = fail ]]; then return 1; fi
}
for update_status in ok fail; do
  log=$(mktemp)
  retry=
  result=0
  install_packages test > "$log.output" 2>&1 || result=$?
  echo "Update $update_status, final status $result, calls $(paste -sd, "$log")"
  if [[ $update_status = ok ]]; then
    test "$result" = 0
    test "$(paste -sd, "$log")" = 'install,apt-get update,apt --fix-broken,install'
  else
    test "$result" = 1
    test "$(paste -sd, "$log")" = 'install,apt-get update'
  fi
  if [[ $VERBOSE_MODE = true ]]; then
    grep 'Retry output from apt-get update' "$log.output"
    grep 'Retry diagnostics' "$log.output"
  else
    test ! -s "$log.output"
    echo "Quiet retry verified"
  fi
done
