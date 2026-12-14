"""Paired CPU/filesystem replays plus live extension prefetch on hosted Macs."""
from pathlib import Path
import concurrent.futures,hashlib,json,os,platform,re,shutil,stat,subprocess,tempfile,time
kit=Path('kit').resolve()
arch=platform.machine()
sample=int(os.environ['SAMPLE'])
node=os.environ['PHP_DARWIN_NODE']
proof=json.load(open(kit/'proof/packs.json'))
packages={a['name']:a for a in json.load(open('packs.json')) if a['architecture']==arch}
php=next((kit/'combined').glob('php*.json'))
prefix=Path(json.load(open(php))['brew_prefix'])
scan=prefix/'etc/php/8.7/conf.d'
allnames=['apcu','imagick','mongodb','memcached','amqp','yaml','ssh2','rdkafka','redis']
meta={}
for name,a in packages.items():
    meta[name]=json.loads(subprocess.check_output(['tar','-xOf',kit/'packs'/a['file'],'metadata.json']))
    assert meta[name]['name']==name and meta[name]['architecture']==arch
rows=[]
def save(record):
    print('PHASE',json.dumps(record),flush=True)
    rows.append(record)
    Path('evidence/phases.json').write_text(json.dumps(rows))
def diff(start):return round((time.monotonic_ns()-start)/1e9,6)
def tree(root):
    entries={}
    for p in root.rglob('*'):
        s=p.lstat()
        if p.is_symlink():value=os.readlink(p)
        elif p.is_file():value=hashlib.sha256(p.read_bytes()).hexdigest()
        else:continue
        entries[str(p.relative_to(root))]=(s.st_mode,s.st_uid,s.st_gid,value)
    return entries
def run(args,**env):
    proc=subprocess.run(args,env=dict(os.environ,**env),stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True)
    if proc.returncode or 'fallback remains' in proc.stdout or 'Extension cache ' in proc.stdout:
        raise RuntimeError((args,proc.returncode,proc.stdout[-2200:]))
    return proc.stdout
def stage(d,variant,names):
    entries={}
    for n in names:
        a=packages[n]
        changed=proof[n].get(variant)
        sha=changed['sha256'] if changed else a['sha256']
        file=a['file'].replace(a['sha256'],sha)
        source=kit/(variant if changed else 'packs')/a['file']
        f=d/file
        try:os.link(source,f)
        except OSError:shutil.copyfile(source,f)
        entry=dict(meta[n],file=file,sha256=sha,bytes=f.stat().st_size)
        (d/(n+'.json')).write_text(json.dumps(entry))
        entries[n]=entry
    (d/'requested.txt').write_text('\n'.join(names))
    return entries
def prepare(d,variant,names,entries):
    # Before the ordinary symlink/metadata checks, replace only exact copies
    # from the matching peer archive. No cross-pack links enter the installed tree.
    options={}
    if variant=='shared':
        options['SHARED_PLAN']=str(d/'copies.json')
        plan={n:{k:dict(info,source=str(d/(info['owner']+'-'+entries[info['owner']]['sha256']+'.stage')/k))
                  for k,info in proof[n].get('shared',{}).get('copies',{}).items()} for n in names}
        Path(options['SHARED_PLAN']).write_text(json.dumps(plan))
    start=time.monotonic_ns()
    tasks={}
    def worker(name):
        for owner in {i['owner'] for i in proof[name].get('shared',{}).get('copies',{}).values()} if variant=='shared' else []:
            tasks[owner].result()
        run([node,'prepare.cjs','prepare',d,name],**options)
    with concurrent.futures.ThreadPoolExecutor(max_workers=9) as pool:
        for n in sorted(names,key=lambda n:n not in ['amqp','imagick']):
            tasks[n]=pool.submit(worker,n)
        for f in tasks.values():f.result()
    return diff(start)
def activate(d,method,names):
    envfile=d/'export'
    start=time.monotonic_ns()
    log=run([node,kit/(method+'.cjs'),'activate',d,php,scan],GITHUB_ENV=str(envfile))
    seconds=diff(start)
    assert all(f'Installed {n} from its separate extension cache' in log for n in names),log
    env=dict(line.split('=',1) for line in envfile.read_text().splitlines()) if envfile.exists() else {}
    required=sorted(set(m for n in names for m in meta[n]['modules']))
    check="""$need=json_decode($argv[1],true);foreach($need as $n)if(!extension_loaded($n))exit(2);
    $id='abcdef123456abcdef123456'; if((string)new MongoDB\\BSON\\ObjectId($id)!==$id)exit(3);
    $m = new MongoDB\\Driver\\Manager('mongodb://localhost:27017/?authMechanism=SCRAM-SHA-256&authSource=admin&serverSelectionTimeoutMS=30',['username'=>'user','password'=>'test']);
    if (count($need)>1) {$im=new Imagick();$im->newImage(2,2,'red','png'); if(!strlen($im->getImageBlob()))exit(4);}
    echo 'ok';"""
    output=run(['php','-r',check,json.dumps(required)],**env)
    assert output.strip()=='ok',output[:500]
    return seconds
def alternate(options,repeat):
    i=(sample-1)%len(options)
    order=options[i:]+options[:i]
    return order[::-1] if repeat%2 else order
def benchmark(names,mode):
    group={}
    variants=['control','lean'] if mode=='mongodb' else ['control','shared','lean']
    for repeat in range(2):
        for variant in alternate(variants,repeat):
            with tempfile.TemporaryDirectory(dir=os.environ['RUNNER_TEMP']) as t:
                d=Path(t).resolve()
                entries=stage(d,variant,names)
                seconds=prepare(d,variant,names,entries)
                for n,e in entries.items():
                    root=d/(n+'-'+e['sha256']+'.stage')
                    current=tree(root)
                    if variant=='lean' and n=='mongodb':
                        assert not list(root.rglob('libicu*.dylib'))
                        for binary in [root/'modules/mongodb.so',*list((root/'kegs').rglob('*.dylib'))]:
                            if binary.is_symlink():continue
                            lib=subprocess.check_output(['otool','-L',binary],text=True)
                            assert 'libicu' not in lib and 'icu4c' not in lib
                    for key in proof[n].get('lean',{}).get('omitted',[]):
                        if variant=='lean':assert key not in current
                        else:current.pop(key)
                    assert group.setdefault(n,current)==current,(n,variant)
                if repeat==0 and not os.getenv('PREPARE_ONLY'):
                    activate(d,'control',names)
                save(dict(phase='prepare',mode=mode,method=variant,seconds=seconds,repeat=repeat,bytes=sum(e['bytes'] for e in entries.values())))
    if os.getenv('PREPARE_ONLY'):return
    # Warm the unmodified extension store; every timed run uses a fresh stage.
    for repeat in range(2):
        methods=['control','combined'] if mode=='mongodb' else ['control','context','batch','combined']
        for method in alternate(methods,repeat):
            with tempfile.TemporaryDirectory(dir=os.environ['RUNNER_TEMP']) as t:
                d=Path(t).resolve()
                entries=stage(d,'control',names)
                prepare(d,'control',names,entries)
                seconds=activate(d,method,names)
                save(dict(phase='activate',mode=mode,method=method,seconds=seconds,repeat=repeat))
    for i,method in enumerate(['cache','control','cache'] if sample%2 else ['cache','cache','control']):
        with tempfile.TemporaryDirectory(dir=os.environ['RUNNER_TEMP']) as t:
            d=Path(t).resolve()
            start=time.monotonic_ns()
            log=run([node,kit/(method+'.cjs'),'prefetch',d,'8.7','release','nts',arch,*names],GITHUB_JOB='phase_'+mode)
            seconds=diff(start)
            count=log.count('Downloading ')
            assert count==(0 if method=='cache' and i>0 else len(names)),log
            for n in names:
                assert json.load(open(d/(n+'.json')))['sha256']==packages[n]['sha256']
            save(dict(phase='prefetch',mode=mode,method='fill' if i==0 else method,seconds=seconds,downloads=count))
def inject():
    src=(kit/'control.cjs').read_text()
    mark='    preparedMetadata(stage, entry);'
    assert src.count(mark)==1
    Path('prepare.cjs').write_text(src.replace(mark,"""    if (process.env.SHARED_PLAN) {
      const plan = JSON.parse(fs.readFileSync(process.env.SHARED_PLAN))[name];
      for (const [relative, info] of Object.entries(plan)) {
        if (!safePath(relative) || !relative.startsWith('kegs/')) throw new Error('Invalid shared path');
        const dest=path.join(stage, relative);
        if (!fs.lstatSync(info.source).isFile() || fs.realpathSync(path.dirname(dest)) !== path.dirname(dest)) throw new Error('Unsafe copy');
        fs.copyFileSync(info.source, dest, fs.constants.COPYFILE_FICLONE | fs.constants.COPYFILE_EXCL);
        if (digest(fs.readFileSync(dest)) !== info.sha) throw new Error('Mismatching pack file');
        fs.chmodSync(dest, info.mode);
      }
    }
"""+mark))
if __name__=='__main__':
    inject()
    benchmark(['mongodb'],'mongodb')
    benchmark(allnames,'all')
