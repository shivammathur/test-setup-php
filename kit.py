import concurrent.futures, importlib.util, json, os, subprocess, sys
from pathlib import Path
assert sys.platform=='linux'
sys.path.insert(0,str(Path('tools/scripts/release').resolve()))
spec=importlib.util.spec_from_file_location('rep',Path('tools/scripts/release/repackage-installer.py').resolve())
rep=importlib.util.module_from_spec(spec)
spec.loader.exec_module(rep)
import compact_extensions as ce
arch=sys.argv[1]
php=next(a for a in json.load(open('php.json'))['assets'] if a['architecture']==arch)
packs=[p for p in json.load(open('ext.json'))['assets'] if p['architecture']==arch]
kit=Path('kit')
for part in ('control','combined','packs','proof'):(kit/part).mkdir(parents=True)
def get(a):
 folder='packs' if 'file' in a else 'control'
 file=a.get('file') or a['download']
 tag=a.get('release','extensions' if folder=='packs' else 'php-8.7')
 dst=kit/folder/(a.get('file') or a['name'])
 rep.fetch(['https://github.com/shivammathur/php-darwin/releases/download/'+tag+'/'+file,
            'https://artifacts.php-darwin.setup-php.com/'+tag+'/'+file],dst,a['sha256'])
 assert dst.stat().st_size==a['bytes']
with concurrent.futures.ThreadPoolExecutor(max_workers=5) as pool:list(pool.map(get,[php,*packs]))
a=kit/'control'/php['name']
(kit/'control'/(a.name+'.sha256')).write_text(php['sha256']+'  '+a.name+'\n')
subprocess.run(['git','-C','tools','show','HEAD:scripts/install.sh'],stdout=(kit/'control/install.sh').open('wb'),check=True)
env={**os.environ,'PHP_DARWIN_RELEASE_MANIFEST':str(Path('php.json').resolve())}
subprocess.run(['bash','tools/scripts/installer/generate-install.sh',kit/'combined/install.sh'],env=env,check=True)
proof=rep.repack(a,php,kit/'combined',kit/'proof')
print(proof,flush=True)
metadata=json.loads((kit/'combined'/php['name'].replace('.tar.zst','.json')).read_text())
assert len(metadata['base_frames'])==3
inventory=ce.inventory(a,php)
for p in packs:
 desc=ce.compact(kit/'packs'/p['file'],p,inventory,kit/'packs')
 if desc:p['compact']=desc
assert sum('compact' in p for p in packs)==7
(kit/'packs/extensions-8.7-manifest.json').write_text(json.dumps(dict(schema=1,assets=packs)))
