. /etc/os-release
. action/src/scripts/unix.sh
. action/src/scripts/tools/ppa.sh
debug=release
runner=github
list_dir=$(mktemp -d)
key_dir=$(mktemp -d)
chmod 755 "$list_dir" "$key_dir"
sources_format=deb822
cat > "$list_dir/php.sources" <<EOF
Types: deb deb-src
URIs: $lpc_ppa/ondrej/php/ubuntu
Suites: $VERSION_CODENAME
Components: main
EOF
targets() {
  apt-get -o "Dir::Etc::sourceparts=$list_dir" -o Dir::Etc::sourcelist=- indextargets --no-release-info --format '$(IDENTIFIER) $(REPO_URI)' | sort -u | grep -E '^(Sources|Packages) '
}
printf 'Index targets before setup\n'
targets || exit 1
add_ppa ondrej/php
printf 'add_ppa returned %s\n' "$?"
printf 'Index targets after setup\n'
targets || exit 1
for source in "$list_dir"/*; do cat "$source"; done
