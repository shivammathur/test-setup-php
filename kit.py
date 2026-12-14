"""Private Linux-only replay archives. No release API or compilation."""
import concurrent.futures, hashlib, importlib.util, json, os, re, subprocess, sys, tarfile, tempfile
from pathlib import Path
assert sys.platform=='linux'
spec=importlib.util.spec_from_file_location('rep',Path('tools/scripts/release/repackage-installer.py').resolve())
rep=importlib.util.module_from_spec(spec)
spec.loader.exec_module(rep)
arch=sys.argv[1]
entry=json.load(open('inputs.json'))['8.7'][arch]
packs=[p for p in json.load(open('packs.json')) if p['architecture']==arch]
kit=Path('kit')
for part in ('control','combined','packs','lean','shared','proof'):
    (kit/part).mkdir(parents=True)
def get(meta):
    folder='packs' if 'file' in meta else 'control'
    tag=meta.get('release','extensions' if folder=='packs' else 'php-8.7')
    file=meta.get('file') or meta['download']
    output=kit/folder/(meta.get('file') or meta['name'])
    rep.fetch(['https://github.com/shivammathur/php-darwin/releases/download/'+tag+'/'+file,
               'https://artifacts.php-darwin.setup-php.com/'+tag+'/'+file],output,meta['sha256'])
    assert output.stat().st_size==meta['bytes'] and rep.digest(output)==meta['sha256']
    print('Verified',file,flush=True)
def generate(name,patches):
    for patch in patches:
        subprocess.run(['git','apply','../'+patch+'.patch'],cwd='tools',check=True)
    with (kit/(name+'.cjs')).open('wb') as out:
        subprocess.run(['node','tools/scripts/installer/install-extensions.cjs','standalone'],stdout=out,check=True)
    if name in ('control','combined'):
        subprocess.run(['node','tools/scripts/installer/generate-install.cjs',kit/name/'install.sh'],check=True)
    if name!='combined':
        for patch in patches[::-1]:
            subprocess.run(['git','apply','-R','../'+patch+'.patch'],cwd='tools',check=True)
def php():
    a=kit/'control'/entry['name']
    (kit/'control'/(a.name+'.sha256')).write_text(entry['sha256']+'  '+a.name+'\n')
    result=rep.repack(a,entry,kit/'combined',kit/'proof')
    print('Repack',result,flush=True)
    for name in ('control','combined'):
        for m,f in rep.members(kit/name/a.name):
            if m.name==rep.CONTROLLER:
                src=f.read()
                assert hashlib.sha256(src).hexdigest()==(entry['controller'] if name=='control' else result['installer_sha256'])
                assert (kit/(name+'.cjs')).read_bytes() in src
                (kit/name/'definitions.sh').write_bytes(src.split(b'\nPHP_DARWIN_PHASE=input\n')[0])
def modified(source,out,omit):
    # Preserve raw records, including PAX data and legal notices.
    with tempfile.TemporaryDirectory() as td:
        t=Path(td)/'raw.tar'
        subprocess.run(['zstd','-qdc',source],stdout=t.open('wb'),check=True)
        raw=t.read_bytes()
        with tarfile.open(t,'r:') as tar:
            rows=list(tar)
        assert not any(m.islnk() or m.issparse() for m in rows)
        sizes=[m.offset for m in rows]+[len(raw)]
        data=b''.join(raw[sizes[i]:sizes[i+1]] for i,m in enumerate(rows) if m.name not in omit)
        subprocess.run(['zstd','-q','-19','-T2','-o',out],input=data+b'\0'*1024,check=True)
        def records(path):
            return {m.name:rep.record(m,f.read() if f else None) for m,f in rep.members(path)}
        before=records(source)
        after=records(out)
        assert set(before)-set(after)==omit
        assert rep.verify_payload(before,after,omit)>0
        return dict(sha256=rep.digest(out),size=out.stat().st_size)
def dependencies():
    owners={}
    result={}
    preserve=re.compile(json.load(open('tools/conf/archive-policy.json'))['preserve_pattern'],re.I)
    for p in sorted(packs,key=lambda p:p['name']):
        name=p['name']
        src=kit/'packs'/p['file']
        icu=set()
        copies={}
        for m,f in rep.members(src):
            if not f:continue
            b=f.read()
            if name=='mongodb':
                if m.name.startswith('kegs/icu4c@79/'):
                    if not preserve.search(m.name):icu.add(m.name)
                elif m.name!='metadata.json':
                    assert b'libicu' not in b.lower() and b'icu4c' not in b.lower(),m.name
            if m.name.startswith('kegs/') and len(b)>=65536 and not preserve.search(m.name):
                digest=hashlib.sha256(b).hexdigest()
                key=(m.name,digest,m.mode)
                if key in owners:
                    copies[m.name]=dict(owner=owners[key],sha=digest,mode=m.mode)
                elif name in ('amqp','imagick'):
                    owners[key]=name
        rec={'bytes':p['bytes']}
        if icu:
            # Avoid dangling links without removing any other files.
            for m,f in rep.members(src):
                if m.issym() and m.name.startswith('kegs/icu4c@79/'):icu.add(m.name)
            assert len(icu)>5 and not any(preserve.search(k) for k in icu)
            rec['lean']=modified(src,kit/'lean'/p['file'],icu)
            rec['lean']['omitted']=sorted(icu)
        if copies:
            rec['shared']=modified(src,kit/'shared'/p['file'],set(copies))
            rec['shared']['copies']=copies
        result[name]=rec
        print('Extension sizes',name,rec['bytes'],rec.get('lean',{}).get('size'),rec.get('shared',{}).get('size'),flush=True)
    assert len(result)==9 and 'lean' in result['mongodb']
    (kit/'proof'/'packs.json').write_text(json.dumps(result,indent=2))
with concurrent.futures.ThreadPoolExecutor(max_workers=5) as pool:
    downloads=[pool.submit(get,p) for p in [entry]+packs]
    generate('control',[])
    for name in ('batch','context','cache'):
        generate(name,[name])
    generate('combined',['batch','context','cache','inventory'])
    for task in downloads: task.result()
    jobs=[pool.submit(fn) for fn in (php,dependencies)]
    for task in jobs:task.result()
