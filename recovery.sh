
: > "$RUNNER_TEMP/brew.log"
brew() {
  echo "$*" >> "$RUNNER_TEMP/brew.log"
  if [[ $MODE == partial && $1 == install && $# -gt 5 && ! -f "$RUNNER_TEMP/injected" ]]; then
    # Simulate an interruption after the first two real formulae have installed.
    command brew "${@:1:5}" || return 1
    touch "$RUNNER_TEMP/injected"
    return 1
  fi
  if [[ $MODE == relink && $1 == link && "$*" == *"excimer@$VERSION"* && ! -f "$RUNNER_TEMP/refreshed" ]]; then
    return 1
  fi
  if [[ $MODE == quiet && $1 == install ]]; then
    sleep 11
    command brew "$@" >/dev/null 2>&1 || return 1
    echo brew-finished >> "$RUNNER_TEMP/brew.log"
    return 0
  fi
  command brew "$@"
}
if [[ $MODE == relink || $MODE == recopy ]]; then
  update_dependencies() {
    touch "$RUNNER_TEMP/refreshed"
    patch_brew
  }
fi
if [[ $MODE == recopy ]]; then
  sudo() {
    if [[ $1 == cp && $2 == */excimer.so && ! -f $RUNNER_TEMP/refreshed ]]; then
      touch "$RUNNER_TEMP/failed-copy"
      return 1
    fi
    command sudo "$@"
  }
fi
if [[ $MODE == quiet ]]; then
  eval "$(declare -f add_log | sed '1s/add_log/original_log/')"
  add_log() {
    echo "result $*" >> "$RUNNER_TEMP/brew.log"
    original_log "$@"
  }
fi
