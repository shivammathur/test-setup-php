import hashlib, json, os, pathlib, platform, subprocess
from pathlib import Path
v = os.environ['PHP_VERSION']
prefix = Path(subprocess.check_output(['brew', '--prefix'], text=True).strip())
for n in ['aspell', 'icu4c@79']:
    print('EXISTING', n, (prefix / 'opt' / n).resolve())
if os.environ['PROFILE_MODE'] != 'reuse':
    raise SystemExit(0)
assert os.environ.get('GITHUB_ACTIONS') == 'true' and v == '8.3'
arch = platform.machine()
info = json.loads(Path('scripts/assets.json').read_text())[arch]
archive = Path(os.environ['RUNNER_TEMP']) / 'seed.tar.zst'
subprocess.run(['curl','-fsSL','--retry','2','--max-time','120','-o',archive,'https://github.com/shivammathur/php-darwin/releases/download/php-8.3/'+info['download']], check=True)
assert hashlib.sha256(archive.read_bytes()).hexdigest() == info['sha256']
for keg in info['kegs']:
    name = keg.split('/')[1]
    path = prefix / keg
    link = prefix / 'opt' / name
    if not path.exists():
        subprocess.run(['tar','--ignore-zeros','-xkmpf',archive,'--no-same-owner','--numeric-owner','-C',prefix,keg], check=True)
    assert (path / 'INSTALL_RECEIPT.json').is_file()
    if link.is_symlink() and link.resolve() != path:
        link.unlink()
    if not link.exists():
        link.symlink_to('../'+keg)
    assert link.resolve() == path
    print('ACTIVE', name, link.resolve())
