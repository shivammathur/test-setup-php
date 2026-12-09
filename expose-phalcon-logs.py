from pathlib import Path
p=Path('setup-php/src/scripts/extensions/phalcon.sh');s=p.read_text();needle='add_phalcon"$extension_major_version" >/dev/null 2>&1';assert needle in s;p.write_text(s.replace(needle,'add_phalcon"$extension_major_version"'))
p=Path('setup-php/src/scripts/linux.sh');s=p.read_text();start=s.index('install_packages() {');end=s.index('\n}',start)+2;part=s[start:end];p.write_text(s[:start]+part.replace(' >/dev/null 2>&1','')+s[end:])
p=Path('setup-php/src/scripts/extensions/add_extensions.sh');s=p.read_text();start=s.index('pecl_install() {');end=s.index('\n}',start)+2;part=s[start:end];p.write_text(s[:start]+part.replace(' >/dev/null 2>&1','')+s[end:])
