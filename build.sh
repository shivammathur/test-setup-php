#!/usr/bin/env bash
set -euo pipefail
cd image
case $PLATFORM in
  linux/amd64) suffix=amd64 ;;
  linux/arm64) suffix=arm64v8 ;;
  linux/arm/v7) suffix=arm32v7 ;;
  *) exit 1 ;;
esac
tag=$OS
if [[ $SERIES != all ]]; then tag=php-$SERIES-$OS; fi
docker buildx build --load --progress=plain --platform "$PLATFORM" \
  --build-arg type=full --build-arg "PHP_VERSION=$SERIES" \
  --cache-from "type=registry,ref=shivammathur/node:$tag-$suffix" \
  --cache-from "type=registry,ref=shivammathur/node:$OS-slim-$suffix" \
  -t candidate:local -f "Dockerfile_$OS" .
