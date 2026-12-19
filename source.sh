#!/usr/bin/env bash
set -eo pipefail
cd "$(mktemp -d)"
curl -fsSL --retry 4 --retry-all-errors --max-time 75 https://pecl.php.net/get/rdkafka-6.0.5.tgz -o rdkafka.tgz
echo "0af6b665c963c8c7d1109cec738034378d9c8863cbf612c0bd3235e519a708f1  rdkafka.tgz" | sha256sum -c -
tar xzf rdkafka.tgz
cd rdkafka-6.0.5
phpize
./configure --with-rdkafka
make -j3 > /tmp/rdkafka-make.log 2>&1 || { tail -20 /tmp/rdkafka-make.log; exit 1; }
php -n -d extension="$PWD/modules/rdkafka.so" --ri rdkafka
php -n -d extension="$PWD/modules/rdkafka.so" -r 'new RdKafka\Conf(); echo "RdKafka loaded\n";'
