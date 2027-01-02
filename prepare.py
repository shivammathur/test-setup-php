"""Stage the selected measured ncc output over one pinned setup-php checkout."""
import hashlib
import os
import shutil
from pathlib import Path

root = Path('setup-php')
out = root / 'dist/index.js'
bundles = Path('bundles')
shutil.copyfile(out, bundles / 'current.js')
for name, sha in {
    'current': 'a0b476bf28e10bd47703b499a2217109da29d99e2c0876e9b361b76c76cf95bc',
    'loader': 'ad960fb8e3f1b7d7d04628defd30bc5232b164d9172c50a4c6d08354c801d95a',
    'bundled': 'dce16f427ee25b1ceca775d63b7ffd89d12f9a3ec0a72613fc82bb6cddb8c656',
}.items():
    blob = (bundles / (name + '.js')).read_bytes()
    assert hashlib.sha256(blob).hexdigest() == sha, name
    print(name, len(blob), sha)
which = os.environ['VARIANT']
shutil.copyfile(bundles / (which + '.js'), out)
if which == 'loader':
    shutil.copyfile(bundles / 'cache.mjs', root / 'src/scripts/cache.mjs')
    fn = root / 'action.yml'
    manifest = fn.read_text().replace('inputs:\n', """inputs:
  cache:
    description: 'Optional caches (disabled for benchmark)'
    required: false
""", 1)
    fn.write_text(manifest.rstrip() + "\n  post: 'src/scripts/cache.mjs'\n  post-if: success()\n")
