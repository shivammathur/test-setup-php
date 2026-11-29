#!/usr/bin/env bash
set -eo pipefail
. /etc/os-release
. "$GITHUB_WORKSPACE/action/src/scripts/unix.sh"
. "$GITHUB_WORKSPACE/action/src/scripts/tools/ppa.sh"
runner=github
debug=release
sources_digest() { find /etc/apt/sources.list.d -type f -exec sha256sum {} + | sort; }
before=$(sources_digest)
if add_ppa; then
  echo 'add_ppa succeeded even though both key downloads failed' >&2
  exit 1
fi
python3 qa/key_trace.py keys-down /var/tmp/sury-key-qa/requests.tsv
cat /var/tmp/sury-key-qa/requests.tsv
[[ $(sources_digest) == "$before" ]]
[[ ! -e "$key_dir/sury-php-keyring.gpg" && ! -s /var/tmp/qa-sury-updates ]]
echo "$VERSION_ID $START_STATE: both key downloads failed, zero keyserver requests, zero Sury APT updates, original sources intact."
