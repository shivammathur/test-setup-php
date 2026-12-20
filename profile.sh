
# Time only commands in the generated action script, preserving their streams.
brew() {
  local TIMEFORMAT="brew-$1 %3R"
  echo "brew $*" >> "$RUNNER_TEMP/brew-commands"
  { time command brew "$@" >&3 2>&4; } 3>&1 4>&2 2>>"$RUNNER_TEMP/times"
}
php() {
  local TIMEFORMAT='php-modules %3R'
  if [ "$1" = -m ]; then
    { time command php "$@" >&3 2>&4; } 3>&1 4>&2 2>>"$RUNNER_TEMP/times"
  else
    command php "$@"
  fi
}
