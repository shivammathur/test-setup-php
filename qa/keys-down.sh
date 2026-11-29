#!/usr/bin/env bash
set -eo pipefail
. /etc/os-release
. "$GITHUB_WORKSPACE/action/src/scripts/unix.sh"
. "$GITHUB_WORKSPACE/action/src/scripts/tools/ppa.sh"
runner=github
debug=release
sources_digest() { find /etc/apt/sources.list.d -type f -exec sha256sum {} + | sort; }
before=$(sources_digest)
if [[ "$START_STATE" == launchpad-mirror ]]; then
  fixture=$(cat evidence/fixture-path.txt)
  before=$(printf '%s\n' "$before" | grep -Fv -- "  $fixture")
fi
if add_ppa; then
  echo 'add_ppa succeeded even though both key downloads failed' >&2
  exit 1
fi
python3 qa/key_trace.py keys-down /var/tmp/sury-key-qa/requests.tsv
cat /var/tmp/sury-key-qa/requests.tsv
[[ $(sources_digest) == "$before" ]]
if [[ "$START_STATE" == launchpad-mirror ]]; then
  [[ ! -e "$fixture" ]]
  if apt-get indextargets --no-release-info --format '$(REPO_URI)' | grep -F '/ondrej/php/ubuntu'; then exit 1; fi
fi
[[ ! -e "$key_dir/sury-php-keyring.gpg" && ! -s /var/tmp/qa-sury-updates ]]
echo "$VERSION_ID $START_STATE: both key downloads failed, zero keyserver requests, zero Sury APT updates, unrelated sources intact."
