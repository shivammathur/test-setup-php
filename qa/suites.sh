#!/usr/bin/env bash
set -eo pipefail
. /etc/os-release
. action/src/scripts/tools/ppa.sh
work=$(mktemp -d)
key_dir="$work/keys"
RUNNER_TEMP="$work/stamps"
mkdir "$key_dir" "$RUNNER_TEMP"
key="$key_dir/ondrej-php-keyring"
touch "$key"
old="https://ppa.launchpadcontent.net/ondrej/php/ubuntu"
vendor="https://vendor.example/ubuntu"
primary="https://packages.sury.org/php/"
suite="$VERSION_CODENAME"
previous=jammy
[[ "$suite" != "$previous" ]] || previous=focal
# Only replace the network index refresh. APT enumerates the actual source files.
echo fetched > "$work/index"
is_gpg_keyring() { test -s "$1"; }
add_key() { test -s "$4"; }
update_lists_helper() { :; }
apt-get() {
  if [[ "$*" = *'$(FILENAME)'* ]]; then echo "$work/index"; else command apt-get "$@"; fi
}
runner=github debug=release
printf 'test key\n' > "$key_dir/sury-php-keyring.gpg"
for format in deb deb822; do
  for location in shared managed; do
    list_dir="$work/$format-$location"
    mkdir "$list_dir"
    sources_format=$format
    name=$location
    [[ "$location" != managed ]] || name="setup-php-ubuntu-sury-$suite"
    file="$list_dir/$name.$(get_sources_extension "$format")"
    if [[ "$format" = deb822 ]]; then
      printf 'Types: deb deb-src\r\nURIs: %s\r\n %s\r\nSuites: %s\r\n %s\r\nComponents: main\r\nSigned-By: %s' "$old" "$vendor" "$suite" "$previous" "$key" > "$file"
    else
      for uri in "$vendor" "$old"; do for dist in "$previous" "$suite"; do
        for type in deb deb-src; do echo "$type [signed-by=$key] $uri $dist main"; done
      done; done > "$file"
    fi
    expected=$(
      for index in Packages Sources; do
        echo "$index $vendor/ $suite"; echo "$index $vendor/ $previous"
        echo "$index $old/ $previous"; echo "$index $primary $suite"
      done | sort
    )
    for attempt in 1 2; do
      add_ppa
      actual=$(command apt-get -o Dir::Etc::sourcelist=- -o Dir::Etc::sourceparts="$list_dir" indextargets --no-release-info --format '$(IDENTIFIER) $(REPO_URI) $(RELEASE)' | grep -E '^(Packages|Sources) ' | sort -u)
      diff -u <(echo "$expected") <(echo "$actual")
      [[ -e "$key" ]]
    done
    echo "Verified $format / $location including repeated setup"
  done
done
