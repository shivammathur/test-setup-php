#!/usr/bin/env bash
set -eu
. /etc/os-release
# Fixtures exercise real apt-get. Clear only their localhost indexes across scenarios.
check() {
  sudo find /var/lib/apt/lists -name '*127.0.0.1*' -delete
  sudo find /tmp -ignore_readdir_race -maxdepth 1 -type f -name 'os_lists_refresh_*' -delete
  bash qa/test-case.sh "$@"
}
check cleanup-forms bash qa/cleanup-forms.sh
check lookup bash qa/lookup.sh
check generic bash qa/generic.sh
check direct-mirror bash qa/direct-mirror.sh
if [[ "$ID" == debian ]]; then
  check debian-rotate bash qa/debian-rotate.sh
  check debian-release-debug bash qa/debian.sh
else
  check launchpad-keys bash qa/ppa-key-policy.sh
  # Selection checks both cache hits and per-source APT traffic in hosted mode.
  check selection env runner=github bash qa/selection.sh
  check recovery env ImageOS="ubuntu${VERSION_ID/./}" RUNNER_ENVIRONMENT=github CONTAINER= ACT= runner=github bash qa/recovery.sh
fi
for route in primary mirror; do
  for archive in apache2 php; do
    [[ "$ID/$archive" != debian/php ]] || continue
    check "rotate-$archive-$route" env QA_ROUTE="$route" QA_ARCHIVE="$archive" bash qa/rotate-update.sh
  done
done
