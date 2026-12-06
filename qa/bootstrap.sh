#!/usr/bin/env bash
set -euo pipefail
. /etc/os-release
# Check the original runner or base image before installing any fixture packages.
perl -e 'use warnings FATAL => "inplace";'
[[ "$ID" == "$DISTRO" && ( -z "$DIST_VERSION" || "$VERSION_ID" == "$DIST_VERSION" ) ]]
[[ "$(dpkg --print-architecture)" == "$ARCH" ]]
mkdir -p results
printf '%s\n' "$ID $VERSION_ID $VERSION_CODENAME $(uname -m) $(dpkg --print-architecture) $RUNNER_MODE" | tee results/platform
as_root=()
if (( EUID != 0 )); then as_root=(sudo); fi
if ! command -v apt-ftparchive >/dev/null || ! command -v jq >/dev/null || ! command -v gpg >/dev/null || ! command -v git >/dev/null; then
  # Only use distribution sources to prepare the measurement environment.
  source_file="/etc/apt/sources.list.d/$ID.sources"
  [[ -s "$source_file" ]] || source_file=/etc/apt/sources.list
  opts=(-o "Dir::Etc::sourcelist=$source_file" -o Dir::Etc::sourceparts=- -o APT::Get::List-Cleanup=0 -o Acquire::Retries=3)
  "${as_root[@]}" apt-get "${opts[@]}" -qq update
  "${as_root[@]}" env DEBIAN_FRONTEND=noninteractive apt-get "${opts[@]}" -qq install -y --no-install-recommends apt-utils sudo git curl ca-certificates file jq gnupg python3 xz-utils unzip procps psmisc
fi
