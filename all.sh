#!/usr/bin/env bash
set -eo pipefail
cd builder
. scripts/extensions-cache.sh
cache_php=$(command -v php)
cache_ext_dir=$(php-config --extension-dir)
cache_php_root=/
cache_work=$(mktemp -d)
trap 'rm -rf "$cache_work"' EXIT
cache_read_config "config/extensions/$PHP_VERSION"
cache_core_options
if [[ -e $cache_ext_dir/opcache.so ]]; then
  cache_core_args+=(-d "zend_extension=$cache_ext_dir/opcache.so")
fi
php -n "${cache_core_args[@]}" -m > "$cache_work/modules" 2>&1
cat "$cache_work/modules" | tr '\n' ' '; echo
if grep -iE 'warning|error|unable to load' "$cache_work/modules"; then exit 1; fi
failed=0
seen=()
for so in "$cache_ext_dir"/*.so; do
  name=${so##*/}; name=${name%.so}
  if [[ ${cache_configs[$name]+set} ]]; then
    if ver=$(cache_smoke "$name" /); then
      echo "LOADED $name $ver"
    else
      echo "FAIL-SMOKE $name"
      failed=1
      continue
    fi
  elif ! grep -Fxiq "$name" "$cache_work/modules" && ! { [[ $name == opcache ]] && grep -Fiqx 'Zend OPcache' "$cache_work/modules"; }; then
    echo "FAIL-CORE $name"; failed=1
    continue
  fi
  seen+=("$name")
done
for name in "${cache_names[@]}"; do
  if [[ ! -f "$cache_ext_dir/$name.so" ]] && ! grep -Fixq "$name" "$cache_work/modules"; then
    if [[ $cache_ext_dir == *-asan ]] && ASAN=asan asan_excludes_extension "$name"; then continue; fi
    echo "MISSING $name"; failed=1
  fi
done
echo "CHECKED $PHP_VERSION ${#seen[@]} ${seen[*]}"
exit "$failed"
