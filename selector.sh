php_darwin_configure_homebrew_environment() {
  export HOMEBREW_NO_AUTO_UPDATE=1
  export HOMEBREW_NO_AUTOREMOVE=1
  export HOMEBREW_NO_ENV_HINTS=1
  export HOMEBREW_NO_INSTALL_CLEANUP=1
  export HOMEBREW_NO_INSTALLED_DEPENDENTS_CHECK=1
  unset HOMEBREW_NO_INSTALL_FROM_API
}
php_darwin_select_ruby() {
  local repository candidate

  # macOS system Ruby can spend several seconds loading its standard library
  # for the first time. Homebrew already ships an independent Ruby runtime.
  # Probe only the installed binary; never download or start `brew ruby` here.
  export PHP_DARWIN_RUBY=/usr/bin/ruby
  repository=$(brew --repository 2>/dev/null) || return 0
  candidate="$repository/Library/Homebrew/vendor/portable-ruby/current/bin/ruby"
  if [[ "$repository" = /* ]] && [ -x "$candidate" ] && \
    "$candidate" --disable=gems -rjson -rfileutils -rfind -rtempfile -e 'exit 0' >/dev/null 2>&1; then
    PHP_DARWIN_RUBY=$candidate
  fi
  return 0
}
