#!/usr/bin/env bash
set -euo pipefail
# Test the exact checked-out php-builder installer, including the legacy NTS
# builds for which setup-php normally installs distro packages.
script=setup-php/src/scripts/unix.sh
# shellcheck disable=SC2016
sed -i -e '/^export php_builder_versions=/c\export php_builder_versions="5[.]6|7[.][0-4]|8[.][0-7]"' \
       -e '/^  get -q -e \/tmp\/install.sh /c\  [[ $repo = php-builder ]] || exit 1\n  cp "$GITHUB_WORKSPACE/builder/scripts/install.sh" /tmp/install.sh || exit 1' \
       -e '/^  bash \/tmp\/install.sh /s|$| >/tmp/install.log 2>\&1 \|\| exit 1|' "$script"
bash -n "$script"
grep -Fq 'builder/scripts/install.sh' "$script"
sha256sum builder/scripts/install.sh
bash builder/scripts/tests/install-dependencies.sh
bash builder/scripts/tests/install-platform.sh
