#!/usr/bin/env bash
set -e
src=action/src/scripts/tools/ppa.sh
echo "676da1f1023deba6cdf26a9d174f2412d793daad73c6a539587255646eee8329  $src" | sha256sum -c -
cp "$src" qa/stock.sh
# Minimal container images have neither patch nor git yet. Replace the one hunk
# from the benchmark and verify both file hashes before the action can run.
{
  head -n 41 "$src"
  tail -n +4 qa/faster-apt.patch | sed -e '/^-/d' -e 's/^.//'
  tail -n +51 "$src"
} > qa/fast.sh
echo "c417e271d2a2b6738b5f0583a7b33fd4e6b083066200d7b292147e7e4abd318b  qa/fast.sh" | sha256sum -c -
if [[ "$MODE" == fast ]]; then cp qa/fast.sh "$src"; fi
# shellcheck source=/dev/null
. /etc/os-release
echo "PLATFORM $ID $VERSION_ID $(dpkg --print-architecture) $MODE"
command -v apt-fast || command -v apt-get
