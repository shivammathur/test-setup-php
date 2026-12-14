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
