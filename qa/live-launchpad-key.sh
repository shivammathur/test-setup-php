#!/usr/bin/env bash
set -eo pipefail
. /etc/os-release
. "$GITHUB_WORKSPACE/action/src/scripts/unix.sh"
. "$GITHUB_WORKSPACE/action/src/scripts/tools/ppa.sh"
runner=github
curl_opts+=(--connect-timeout 5 --max-time 15)
key="$RUNNER_TEMP/git-core-ppa.gpg"
add_key git-core/ppa "$lpc_ppa/git-core/ppa/ubuntu" "$VERSION_CODENAME" '' "$key"
expected=$(curl -fsSL --max-time 15 "${lp_api[0]}/~git-core/+archive/ubuntu/ppa" | jq -er .signing_key_fingerprint)
actual=$(gpg --batch --show-keys --with-colons "$key" | awk -F: '$1=="fpr" && !seen++ {print $10}')
[[ "$expected" == "$actual" ]]
echo "Verified git-core/ppa key $actual from the public keyservers."
