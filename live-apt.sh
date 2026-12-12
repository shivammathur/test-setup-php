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
# A matching cache stamp alone cannot supply packages after APT cleanup.
sudo rm "$index"
add_ppa ondrej/php
test -s "$index"
echo "Refreshed $index"
sha256sum -c "$work/before"
# A custom-signed repository must still support mirror fallback on Ubuntu.
sudo rm "$index"
proxy="/etc/apt/apt.conf.d/99-setup-php-outage-qa"
trap 'sudo rm -f "$proxy"' EXIT
echo 'Acquire::https::Proxy::packages.sury.org "http://127.0.0.1:1"; Acquire::Retries "0";' | sudo tee "$proxy" >/dev/null
add_ppa ondrej/php
check_ppa ondrej/php
cat "$check_lists_file"
mirror_index=$(packages_index "$check_lists_file")
[[ "$mirror_index" == *ppa.setup-php.com_sury* ]]
ls -lh "$mirror_index"
sudo rm -f "$proxy"
trap - EXIT
# A custom-signed multi-suite deb-src must retain only the other suite at its original path.
sudo rm "$check_lists_file"
other=jammy
[[ "$VERSION_CODENAME" != jammy ]] || other=noble
cat > "$list_dir/php.sources" <<EOF
Types: deb-src
URIs: https://packages.sury.org/php/
Suites: $VERSION_CODENAME $other
Components: main
Signed-By: $key_dir/vendor.gpg
EOF
add_ppa ondrej/php
config=(-o Dir::Etc::sourcelist="$work/sources.list" -o Dir::Etc::sourceparts="$list_dir")
sudo apt-get "${config[@]}" check
apt-get "${config[@]}" indextargets --no-release-info --format '$(REPO_URI) $(RELEASE) $(IDENTIFIER) $(COMPONENT)' | sort -u | tee "$work/targets"
grep -Fx "Suites: $other" "$list_dir/php.sources"
grep -Fx "Signed-By: $key_dir/vendor.gpg" "$list_dir/php.sources"
for item in "$other Sources" "$VERSION_CODENAME Sources" "$VERSION_CODENAME Packages"; do
  grep -Fx "https://packages.sury.org/php/ $item main" "$work/targets"
done
apt-cache "${config[@]}" policy php8.2-cli | tee "$work/policy"
grep -F 'packages.sury.org/php' "$work/policy"
