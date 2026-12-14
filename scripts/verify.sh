#!/usr/bin/env bash
set -euo pipefail

bash .cache-tools/scripts/tests/e2e/setup-php.test.sh
php -r '
printf("PHP %s, ICU %s\n", PHP_VERSION, INTL_ICU_VERSION);
if (!str_starts_with(INTL_ICU_VERSION, "79.") ||
    Normalizer::normalize("e\u{301}") !== "é") {
    exit(1);
}
'
bins=("$(command -v php)")
if [ "$PHP_DARWIN_REQUIRE_PACKS" = true ]; then
  # shellcheck disable=SC2016
  php -r '
    printf("MongoDB %s\n", phpversion("mongodb"));
    $id = "abcdef123456abcdef123456";
    exit((string) new MongoDB\BSON\ObjectId($id) === $id ? 0 : 1);
  '
  bins+=("$(php-config --extension-dir)/mongodb.so")
fi
links=$(otool -L "${bins[@]}")
printf '%s\n' "$links"
grep -Eq '/libicu(uc|i18n)\.79\.dylib' <<<"$links"
if grep -Eq 'icu4c@78|libicu[a-z]+\.78\.dylib' <<<"$links"; then
  echo "::error::Found an ICU 78 dependency during the $1 install"
  exit 1
fi

if [ "$PHP_DARWIN_REQUIRE_PACKS" = true ]; then
  python3 - "$(php-config --extension-dir)" "$(brew --prefix)" <<'PY'
from pathlib import Path
import json,sys
ext,prefix=map(Path,sys.argv[1:])
shared=0
for name in ['amqp','imagick','memcached','mongodb','rdkafka','redis','ssh2']:
    store=(ext/(name+'.so')).resolve(strict=True).parent.parent
    meta=json.loads((store/'metadata.json').read_text())
    assert meta['name']==name and meta['php_kegs'], name
    for dep in meta['php_kegs']:
        link=store/'kegs'/dep
        assert link.is_symlink() and link.resolve(strict=True)==prefix/'Cellar'/dep,link
    assert all(not (prefix/'Cellar'/d['name']/d['versions'][0]).exists() or d['name'] not in {v.split('/')[0] for v in meta['php_kegs']} for d in meta['dependencies'])
    if name=='mongodb':
        assert not list((store/'kegs').glob('icu4c*'))
    print(name, store.name, len(meta['php_kegs']), 'PHP dependencies shared')
    shared+=len(meta['php_kegs'])
print('Total verified links to PHP',shared)
PY
  # shellcheck disable=SC2016
  php -r '$im=new Imagick(); $im->newImage(12,12,"green","png"); exit(strlen($im->getImageBlob()) ? 0 : 1);'
fi
