from pathlib import Path
p=Path('setup-php/src/scripts/extensions/ibm.sh')
s=p.read_text()
assert 'if ! add_cli_driver >/dev/null 2>&1; then' in s
s=s.replace('if ! add_cli_driver >/dev/null 2>&1; then','if ! add_cli_driver; then')
s=s.replace('--connect-timeout 10 --retry 2)','--connect-timeout 10 --retry 2 --verbose)')
p.write_text(s)
