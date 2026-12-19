from pathlib import Path
import hashlib, os, subprocess

Path('reports').mkdir()
def load(name, digest):
    data=Path(name+'.sh').read_bytes()
    assert hashlib.sha256(data).hexdigest()==digest
    return data.decode()

load('candidate', '199394614768098bcbbb4135b18a304e3844d7570fa52ce39b154a6518794c5f')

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
