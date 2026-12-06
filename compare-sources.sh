. /etc/os-release
. action/src/scripts/unix.sh
. action/src/scripts/tools/ppa.sh
debug=release
runner=github
list_dir=$(mktemp -d)
chmod 755 "$list_dir"
key_dir=$(mktemp -d)
chmod 755 "$key_dir"
sources_format=deb822
cat > "$list_dir/local.sources" <<EOF
Types: deb
URIs: $lpc_ppa/ondrej/php/ubuntu $lpc_ppa/git-core/ppa/ubuntu
Suites: $VERSION_CODENAME
Components: main
EOF
show_uris() {
  apt-get -o "Dir::Etc::sourceparts=$list_dir" -o 'Dir::Etc::sourcelist=-' indextargets --no-release-info --format '$(REPO_URI)' | sort -u
}
echo "APT sources before setup"
show_uris
add_ppa ondrej/php
rc=$?
echo "add_ppa status = $rc"
echo "APT sources after setup"
show_uris
for path in "$list_dir"/*; do cat "$path"; done
