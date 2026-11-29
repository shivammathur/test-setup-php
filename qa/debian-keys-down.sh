#!/usr/bin/env bash
set -eo pipefail
. /etc/os-release
. /action/src/scripts/tools/ppa.sh
debug=release
list_dir=$(mktemp -d)
key_dir=$(mktemp -d)
get() { printf '%s\n' "${@:4}" >> /tmp/attempted; return 1; }
if add_ppa; then exit 1; fi
diff -u <(printf '%s\n' https://packages.sury.org/php/apt.gpg https://ppa.setup-php.com/keys/sury/php.gpg) /tmp/attempted
test -z "$(ls -A "$list_dir")"
test -z "$(ls -A "$key_dir")"
echo 'Debian stopped before writing the Sury source.'
