#!/usr/bin/env bash
set -eo pipefail
. /etc/os-release
. action/src/scripts/unix.sh
. action/src/scripts/tools/ppa.sh
runner=github
debug=release
work=$(mktemp -d)
chmod 755 "$work"
list_dir="$work/sources.list.d"
key_dir="$work/keyrings"
mkdir -p "$list_dir" "$key_dir"
sudo cp /etc/apt/sources.list.d/ubuntu.sources "$list_dir/" 2>/dev/null || true
# Test a real Sury install alongside a different repository and a legacy source.
echo "deb https://ppa.launchpadcontent.net/ondrej/php/ubuntu $VERSION_CODENAME main" > "$list_dir/ondrej-php.list"
echo "deb https://example.org/vendor $VERSION_CODENAME main" >> "$list_dir/ondrej-php.list"
add_ppa ondrej/php
check_ppa ondrej/php
cat "$check_lists_file"
grep -Fx "deb https://example.org/vendor $VERSION_CODENAME main" "$list_dir/ondrej-php.list"
[[ $(wc -l < "$list_dir/ondrej-php.list") -eq 1 ]]
index=$(packages_index "$check_lists_file")
ls -lh "$index"
# Reuse an existing key configured under a custom path, in a different file.
sudo cp "$key_dir/debsuryorg-archive-keyring.gpg" "$key_dir/vendor.gpg"
sudo sed -i 's/debsuryorg-archive-keyring.gpg/vendor.gpg/' "$check_lists_file"
custom="$list_dir/vendor.${check_lists_file##*.}"
sudo mv "$check_lists_file" "$custom"
sha256sum "$custom" > "$work/before"
add_ppa ondrej/php
check_ppa ondrej/php
[[ "$check_lists_file" == "$custom" ]]
sha256sum -c "$work/before"
apt-get -o Dir::Etc::sourcelist="$work/sources.list" -o Dir::Etc::sourceparts="$list_dir" indextargets --no-release-info --format '$(REPO_URI)' | sort -u
[[ ! -e "$list_dir/php.list" && ! -e "$list_dir/php.sources" ]]
