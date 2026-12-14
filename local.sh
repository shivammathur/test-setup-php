#!/bin/bash
set -e
# Feed the public bootstrap the existing fourth local-archive argument.
# The unchanged PHP action and test hook supply the other four arguments.
test "$1" = 8.7 && test "$2" = release && test "$3" = nts && test -z "$4" || exit 2
archive="$BENCH_ROOT/kit/$METHOD/php_8.7-nts-release+darwin_$(uname -m).tar.zst"
NODE_OPTIONS="--require=$BENCH_ROOT/offline.cjs" bash "$BENCH_ROOT/kit/$METHOD/install.sh" "$1" "$2" "$3" "$archive" "${5:-}"
# Under the cache-only hook a missing pack must fail before the action can
# attempt to install that extension from a different source.
for pack in apcu imagick mongodb memcached amqp yaml ssh2 rdkafka redis; do
  case ",${5// /}," in
    *",$pack,"*) grep -Fq "Installed $pack from its separate extension cache" "$RUNNER_TEMP/php-darwin-setup-install.log" || exit 1 ;;
  esac
done
