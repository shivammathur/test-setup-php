#!/usr/bin/env bash
set -euo pipefail
docker run --rm -v "$PWD/setup.sh:/verify-setup.sh:ro" --platform "$PLATFORM" -v "$PWD/action:/action:ro" -v "$PWD/timing.sh:/timing.sh:ro" \
  -e ACT=true -e COMPOSER_ALLOW_SUPERUSER=1 -e GITHUB_ACTIONS=true -e GITHUB_OUTPUT=/tmp/github-output \
  -e GITHUB_WORKSPACE=/tmp -e RUNNER_TEMP=/tmp -e RUNNER_ENVIRONMENT=self-hosted \
  "$1" bash /verify-setup.sh "$2"
