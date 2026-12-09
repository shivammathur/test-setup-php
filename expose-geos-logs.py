from pathlib import Path

root = Path('setup-php/src/scripts')
replacements = {
    'extensions/geos.sh': [
        ('add_geos_helper >/dev/null 2>&1', 'add_geos_helper'),
    ],
    'extensions/source.sh': [
        ('add_devtools phpize >/dev/null 2>&1', 'add_devtools phpize'),
        ('patch_extension "$extension" >/dev/null 2>&1', 'patch_extension "$extension"'),
        ('get -q -n /tmp/"$extension".tar.gz', 'get -v -n /tmp/"$extension".tar.gz'),
    ],
    'extensions/patches/geos.sh': [
        ('get -q -n /tmp/php8.patch', 'get -v -n /tmp/php8.patch'),
        ('get -q -n /tmp/toString.patch', 'get -v -n /tmp/toString.patch'),
        ('2>/dev/null || true', '2>&1 || true'),
    ],
}
for relative, changes in replacements.items():
    path = root / relative
    content = path.read_text()
    for old, new in changes:
        assert old in content, (relative, old)
        content = content.replace(old, new)
    path.write_text(content)
