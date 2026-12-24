#!/usr/bin/env bash
set -euo pipefail
trap 'echo "Verification failed on line $LINENO for ${v:-startup}"' ERR
series=$1
platform=$2
case $platform in
  linux/amd64) arch=amd64 ;;
  linux/arm64) arch=arm64 ;;
  linux/arm/v7) arch=armhf ;;
esac
[[ $(dpkg --print-architecture) == "$arch" ]]
if [[ $series == all ]]; then
  versions='5.6 7.0 7.1 7.2 7.3 7.4 8.0 8.1 8.2 8.3 8.4 8.5 8.6'
  [[ $PHP_VERSION_ALL == "$versions" ]]
  default=$PHP_VERSION_DEFAULT
else
  versions=$series
  default=$series
fi
mkdir -p /run/php
[[ $(command -v php) -ef /usr/bin/php$default ]]
[[ $(command -v php-cgi) -ef /usr/bin/php-cgi$default ]]
for v in $versions; do
  cli=$(php"$v" -n -r 'echo PHP_VERSION;')
  [[ $cli == "$v".* ]]
  pkg=$(dpkg-query -W -f='${Version}' "php$v-cli")
  info=$(dpkg-query -W -f='${db:Status-Status} ${Version}\n' "php$v-cgi" "php$v-fpm" "libapache2-mod-php$v")
  [[ $(grep -Fxc "installed $pkg" <<< "$info") == 3 ]]
  cgi=$(php-cgi"$v" -v)
  fpm=$(php-fpm"$v" -v)
  [[ $cgi == "PHP $cli (cgi-fcgi)"* && $fpm == "PHP $cli (fpm-fcgi)"* ]]
  php-fpm"$v" -t
  echo "SAPI_OK $v $cli $pkg $arch"
done
echo "DEFAULT_OK $default $(node --version)"
