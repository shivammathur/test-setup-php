#!/usr/bin/env bash
set -euo pipefail
(cd candidate && sha256sum -c SHA256SUMS)
sudo install -m 0644 candidate/install.sh /tmp/php-builder-under-test
if [[ $ISSUE = true ]]; then
  php-config8.4 --version
  sha256sum /usr/bin/php8.4 > /tmp/before.sha256
fi
# Only redirect the release installer request. Fetch real packages and tools.
sudo tee /usr/local/bin/curl >/dev/null <<'SH'
#!/usr/bin/env bash
set -eu
if [[ ${!#} = https://github.com/shivammathur/php-builder/releases/latest/download/install.sh ]]; then
  [[ $4 = /tmp/install.sh ]]
  cp /tmp/php-builder-under-test "$4"
  printf 200
else
  exec /usr/bin/curl "$@"
fi
SH
sudo chmod +x /usr/local/bin/curl
[[ $(sudo sh -c 'command -v curl') = /usr/local/bin/curl ]]
cat > /tmp/trace-installer <<'SH'
if [[ $0 = /tmp/install.sh ]]; then
  exec 4>>/tmp/installer.trace
  BASH_XTRACEFD=4
  PS4='+ '
  set -x
fi
SH
