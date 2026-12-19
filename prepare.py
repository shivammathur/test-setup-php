from pathlib import Path
import hashlib

Path('reports').mkdir(exist_ok=True)
assert hashlib.sha256(Path('published.sh').read_bytes()).hexdigest() == '7bc5bfea71696b0927367eb887e2710d44c6f17216fbd47add5a4cb181543e99'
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
