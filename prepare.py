from pathlib import Path
import hashlib, os, subprocess

Path('reports').mkdir()
def load(name, digest):
    data=Path(name+'.sh').read_bytes()
    assert hashlib.sha256(data).hexdigest()==digest
    return data.decode()

load('staging', '5eafd97e3fcb69d00a6833e67e1bc48314c52bf373f008f7036f01b07cf448eb')
load('published', '7bc5bfea71696b0927367eb887e2710d44c6f17216fbd47add5a4cb181543e99')
load('candidate', '3aa2494b7d6a7f62c2b2763f14611645645359859a306745255af02ce01a3acb')

p=Path('setup-php/src/scripts/unix.sh')
text=p.read_text()
needle='  get -q -e /tmp/install.sh '
assert text.count(needle)==1
replacement='''  if [ "$repo" = php-ubuntu ]; then
    bash "$GITHUB_WORKSPACE/time.sh" first "$VARIANT" "${args[@]}"
    return $?
  fi
'''
p.write_text(text.replace(needle,replacement+needle))

# Time the full setup-php action on fresh runners in addition to Bash installer time.
action=Path('setup-php/action.yml')
assert action.read_text().count('dist/index.js')==1
action.write_text(action.read_text().replace('dist/index.js','dist/timed.cjs'))
Path('setup-php/dist/timed.cjs').write_text("""const start = process.hrtime.bigint();
process.on('exit', () => require('node:fs').writeFileSync(process.env.GITHUB_WORKSPACE + '/reports/setup.seconds', String(Number(process.hrtime.bigint() - start) / 1e9)));
import('./index.js');
""")
