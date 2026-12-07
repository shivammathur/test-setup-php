#!/usr/bin/env bash
set -euo pipefail
file=$1
installer_url=https://raw.githubusercontent.com/shivammathur/php-ubuntu/c1c91c048baa6ebde5b4daf26a408a06a5767b63/scripts/install.sh
curl -fsSL --retry 2 "$installer_url" -o staged/install.sh
echo '7bc5bfea71696b0927367eb887e2710d44c6f17216fbd47add5a4cb181543e99  staged/install.sh' | sha256sum -c -
ls -lh "staged/$file"
cat "staged/$file" >/dev/null
python3 -m http.server --bind 127.0.0.1 --directory staged 8765 > "$RUNNER_TEMP/cache-http.log" 2>&1 &
for i in {1..20}; do
  if curl -fsS http://127.0.0.1:8765/install.sh >/dev/null; then break; fi
  sleep 1
done
# The action and installer run as shipped. Route only the two unpublished asset URLs.
cat > "$RUNNER_TEMP/curl-fixture" <<'EOF'
#!/usr/bin/env bash
args=("$@")
for i in "${!args[@]}"; do
  case "${args[i]}" in
    https://github.com/shivammathur/php-ubuntu/releases/latest/download/install.sh)
      args[i]=http://127.0.0.1:8765/install.sh ;;
    https://github.com/shivammathur/php-ubuntu/releases/download/builds/php_*.tar.zst)
      args[i]="http://127.0.0.1:8765/${args[i]##*/}" ;;
  esac
done
exec /usr/bin/curl "${args[@]}"
EOF
sudo install -m 755 "$RUNNER_TEMP/curl-fixture" /usr/local/sbin/curl
test "$(sudo sh -c 'command -v curl')" = /usr/local/sbin/curl
