#!/usr/bin/env bash
set -euo pipefail
access=ro
if [[ $2 == prime ]]; then access=rw; fi
docker run --rm -e USER=root -e GITHUB_REPOSITORY=shivammathur/test-setup-php -e GITHUB_WORKFLOW=warm -e GITHUB_JOB=compare \
  -v "$PWD/snapshot:/snapshot:$access" -v "$PWD/extensions:/extensions:ro" \
  -v "$PWD/setup.sh:/verify-setup.sh:ro" --platform "$PLATFORM" -v "$PWD/$3:/action:ro" -v "$PWD/timing.sh:/timing.sh:ro" \
  -e ACT=true -e COMPOSER_ALLOW_SUPERUSER=1 -e GITHUB_ACTIONS=true -e GITHUB_OUTPUT=/tmp/github-output \
  -e GITHUB_WORKSPACE=/tmp -e RUNNER_TEMP=/tmp -e RUNNER_ENVIRONMENT=self-hosted \
  "$1" bash /verify-setup.sh "$2"
