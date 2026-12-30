#!/usr/bin/env bash
set -euo pipefail
test "$(uname -m)" = x86_64
test "$PHP_VERSION" = 8.6 || test "$PHP_VERSION" = 8.7
test "$(git -C .extension-tap rev-parse HEAD)" = 81cf7804364f7cd46638c4c306ce46ecc5f4b29b
prefix=$(brew --prefix)
test -x "$prefix/opt/autoconf/bin/autoconf"
test -x "$prefix/opt/pkgconf/bin/pkg-config"
test -x "$(php-config --prefix)/bin/phpize"
test "$(php-config --version | cut -d. -f1-2)" = "$PHP_VERSION"
brew list --versions |sort > "$RUNNER_TEMP/before-tap.txt"
taps="$(brew --repository)/Library/Taps/shivammathur"
mkdir -p "$taps"
test ! -e "$taps/homebrew-extensions"
mv .extension-tap "$taps/homebrew-extensions"
cd "$taps/homebrew-extensions"
python3 - <<'PY'
from pathlib import Path
p=Path('Abstract/abstract-php-extension.rb')
s=p.read_text()
old='      depends_on "pkgconf" => :build'
assert s.count(old)==1
s=s.replace(old,'''      if use_installed_tools?
        return
      end
      depends_on "pkgconf" => :build''')
s=s.replace('    def init\n','''    def use_installed_tools?
      return false unless Hardware::CPU.intel? && %w[8.6 8.7].include?(@php_version)
      return false unless %w[raphf uploadprogress].include?(@extension)

      php = HOMEBREW_PREFIX/"opt/php@#{@php_version}/bin"
      php = HOMEBREW_PREFIX/"opt/php/bin" if @php_version == "8.6" && !php.directory?
      (php/"phpize").executable? && (php/"php-config").executable? &&
        (HOMEBREW_PREFIX/"opt/pkgconf/bin/pkg-config").executable?
    end

    def init
''')
s=s.replace('  def safe_phpize\n','''  def safe_phpize
    if self.class.use_installed_tools?
      ENV.prepend_path "PATH", formula_opt_bin("pkgconf").to_s
      ENV.prepend_path "PATH", formula_opt_bin(php_formula).to_s
    end
''')
s=s.replace('  def php_formula\n', '''  def php_formula
    if php_version == "8.6" && self.class.use_installed_tools? && !formula_opt_prefix("php@8.6").directory?
      return "shivammathur/php/php"
    end
''')
p.write_text(s)
PY
git diff --check
git diff --stat
brew trust shivammathur/extensions
for ext in raphf uploadprogress; do
  deps=$(brew deps --direct --include-build --include-test "shivammathur/extensions/$ext@$PHP_VERSION")
  echo "$ext declared build dependencies after checking the existing tools: $deps"
  test "$deps" = autoconf
done
