#!/usr/bin/env bash
set -eo pipefail
. /etc/os-release
. "$GITHUB_WORKSPACE/action/src/scripts/tools/ppa.sh"
list_dir=$(mktemp -d)
sources_format=deb
trap 'rm -rf "$list_dir"' EXIT
printf '%s\n' 'deb https://repo.test stable main' > "$list_dir/primary.list"
printf '%s\n' 'different components' > "$list_dir/secondary.list"
# A refresh failure remains nonfatal for a matching source when called through check_ppa.
update_lists() { return 1; }
check_ppa vendor/php https://repo.test stable
[[ "$check_lists_file" == "$list_dir/primary.list" ]]
check_lists vendor/php '' '^different' || exit 1
[[ "$check_lists_file" == "$list_dir/secondary.list" ]]
if check_lists vendor/php '^missing' '^different'; then exit 1; fi
[[ -z "$check_lists_file" ]]
if check_lists vendor/php '' ''; then exit 1; fi
if check_ppa vendor/php https://elsewhere.test stable; then exit 1; fi
echo 'Verified primary, secondary-only, primary miss, empty lookup, and check_ppa with errexit.'
