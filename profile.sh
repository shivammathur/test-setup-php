
: > "$RUNNER_TEMP/brew.log"
brew() {
  echo "$*" >> "$RUNNER_TEMP/brew.log"
  if [[ $MODE == partial && $1 == install && $# -gt 5 && ! -f "$RUNNER_TEMP/injected" ]]; then
    # Simulate an interruption after the first two real formulae have installed.
    command brew "${@:1:5}" || return 1
    touch "$RUNNER_TEMP/injected"
    return 1
  fi
  command brew "$@"
}
