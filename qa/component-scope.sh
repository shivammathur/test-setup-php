set -eo pipefail
. /etc/os-release
. action/src/scripts/tools/ppa.sh
work=$(mktemp -d)
list_dir="$work/input"
mkdir "$list_dir"
old=http://archive.test/packages
vendor=https://vendor.test/packages
cat > "$list_dir/mixed.sources" <<EOF
Types: deb-src
URIs: $vendor
 $old
Suites: $VERSION_CODENAME
Components: main/debug

Types: deb-src
URIs: $old
Suites: previous
Components: other-suite

Types: deb-src
URIs: $old
Suites: $VERSION_CODENAME
Components: disabled
Enabled: no

Types: deb-src
URIs: $vendor
Suites: $VERSION_CODENAME
Components: vendor-only
EOF
printf '# deb-src %s %s commented\n' "$old" "$VERSION_CODENAME" > "$list_dir/legacy.list"
source_components=$(get_source_components "$VERSION_CODENAME" //archive.test/packages)
[[ "$source_components" == main/debug ]]
for format in deb deb822; do
  list_dir="$work/$format"
  mkdir "$list_dir"
  write_list "$format" test/scope "$ppa_sp/sury/" "$VERSION_CODENAME" 'main/debug main' "/usr/share/keyrings/test.gpg"
  opts=(-o "Dir::Etc::sourceparts=$list_dir" -o Dir::Etc::sourcelist=-)
  sources=$(apt-get "${opts[@]}" indextargets --no-release-info --format '$(COMPONENT)' 'Identifier: Sources')
  bins=$(apt-get "${opts[@]}" indextargets --no-release-info --format '$(COMPONENT)' 'Identifier: Packages' | sort -u)
  [[ "$sources" == main/debug && "$bins" == $'main\nmain/debug' ]]
  printf 'PASS %s: source components %s, binary components %s\n' "$format" "$sources" "${bins//$'\n'/ }"
done
