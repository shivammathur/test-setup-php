from pathlib import Path
import hashlib

Path('reports').mkdir(exist_ok=True)
assert hashlib.sha256(Path('published.sh').read_bytes()).hexdigest() == 'fafc5d993d27108c7a1556227dc11996ac9e466292ca9db0b7042a3a114b1f94'
script = Path('setup-php/src/scripts/unix.sh')
text = script.read_text()
needle = '  get -q -e /tmp/install.sh '
assert text.count(needle) == 1
replacement = '''  if [ "$repo" = php-ubuntu ]; then
    bash "$GITHUB_WORKSPACE/time.sh" first "$VARIANT" "${args[@]}"
    return $?
  fi
'''
script.write_text(text.replace(needle, replacement + needle))
