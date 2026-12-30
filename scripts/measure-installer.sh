#!/usr/bin/env bash
bash() {
  if [ "${repo:-}" != php-darwin ] || [ "${1:-}" != /tmp/install.sh ]; then
    command bash "$@"
    return $?
  fi
  local file="$RUNNER_TEMP/php-darwin-install-cold"
  cp "$1" "$file.sh" || exit 1
  python3 "$GITHUB_WORKSPACE/scripts/profile.py" "$file" "$@" > "$file.log" 2>&1 || exit 1
  cat "$file.log"
}
