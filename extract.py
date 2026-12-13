"""Compare cold extraction into private directories with exact tree checks."""
from pathlib import Path
import hashlib, json, os, platform, shutil, stat, subprocess, sys, tempfile, time

kit = Path('kit').resolve()
sample = int(sys.argv[1])
arch = platform.machine()
rows = []

def sha(file):
    h = hashlib.sha256()
    with file.open('rb') as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b''):
            h.update(block)
    return h.hexdigest()

def digest_tree(root):
    output = {}
    for base, dirs, files in os.walk(root):
        for name in dirs + files:
            file = Path(base)/name
            info = file.lstat()
            if stat.S_ISLNK(info.st_mode):
                value = os.readlink(file)
            elif stat.S_ISREG(info.st_mode):
                value = sha(file)
            elif stat.S_ISDIR(info.st_mode):
                value = None
            else:
                raise ValueError(file)
            output[str(file.relative_to(root))] = (info.st_mode, info.st_uid, info.st_gid, value)
    return output

def run(d, mode, *args, **env):
    script = d/'control.sh'
    cmd = ['/bin/bash', 'phase.sh', script, mode, *args]
    environment = dict(os.environ, **env)
    start = time.monotonic_ns()
    subprocess.run(cmd, env=environment, check=True)
    return round((time.monotonic_ns()-start)/1e9, 6)

def prepare(d, version, source):
    d.mkdir()
    starter, main = source.read_text().split('\nPHP_DARWIN_PHASE=input\n')
    assert 'php_darwin_package_context' in main
    (d/'control.sh').write_text(starter+'\n')
    run(d,'setup',version,d)
    host=(d/'prefix').read_text().strip()
    run(d,'inventory',d,host,PHP_DARWIN_RUBY=(d/'ruby').read_text().strip())
    omit={'var/php-darwin/installer/install.sh',(d/'metadata').read_text().strip()}
    omit.update((d/'exclude').read_text().splitlines())
    omit.update((d/'preserved').read_text().splitlines())
    # Simulate a missing target PHP even if the host already has this keg.
    target,=[k for k in (d/'package-kegs.txt').read_text().splitlines() if k.startswith('Cellar/php@'+v+'/')]
    omit.discard(target)
    # Always keep Aspell for 8.1. Omit the trailing ICU group for the
    # ARM64 prefix case, and exercise the full response on Intel and 8.7.
    parts=proof['parts'][:]
    for p in parts:
        omit.difference_update(p['kegs'])
    if version=='8.1' and arch=='arm64':
        omit.update(parts.pop()['kegs'])
    (d/'exclude').write_text('\n'.join(sorted(omit))+'\n')
    return parts

def combine(d, name, parts):
    file=d/(name+'.bin')
    offset=0
    plan=[]
    ranges=['1-1']
    with file.open('wb') as out:
        for i,p in enumerate(parts):
            variant='control' if name=='raw' else name
            payload=kit/f'{i}.{variant}'
            assert sha(payload)==p['variants'][variant]['sha']
            if name=='raw':
                decoded=d/f'plain-{i}'
                with decoded.open('wb') as stream:
                    subprocess.run(['zstd','-qdc',payload],stdout=stream,check=True)
                assert sha(decoded)==p['raw_sha']
                payload=decoded
            size=payload.stat().st_size
            if i:
                plan.append(' '.join(p['kegs'])+f'\t{offset}\t{size}\n')
                ranges.append(f'{offset}-{offset+size-1}')
            with payload.open('rb') as stream:
                shutil.copyfileobj(stream,out,length=1024*1024)
            offset+=size
            if name=='raw': payload.unlink()
    if name=='control':
        actual=entry if len(parts)==len(proof['parts']) else entry['prefixes'][len(parts)-1]
        assert offset==actual['bytes'] and sha(file)==actual['sha256']
    return file,''.join(reversed(plan)),ranges

def decode(parts, variant):
    start=time.monotonic_ns()
    procs=[subprocess.Popen(['zstd','-qdc',kit/f'{i}.{variant}'],stdout=subprocess.DEVNULL) for i in range(len(parts))]
    assert [proc.wait() for proc in procs]==[0]*len(procs)
    return round((time.monotonic_ns()-start)/1e9,6)

def extract(d):
    parts=prepare(d,v,kit/'controller.sh')
    methods=['control','pipe','level15','window25','fast','raw']
    payload={k:combine(d,k,parts) for k in methods if k!='pipe'}
    payload['pipe']=payload['control']
    times=[]
    order=methods[sample-1:]+methods[:sample-1]
    baseline=None
    for trial in range(2):
        for name in order:
            file,plan,ranges=payload[name]
            log=d/'reads'
            log.write_text('')
            out=d/'tree'
            out.mkdir()
            time.sleep(1)
            took=run(d,'extract',file,out,d/'exclude',d/'managed-paths.txt',d/'package-kegs.txt',
                     plan,READER=name,RANGE_LOG=str(log))
            assert sorted(log.read_text().splitlines())==sorted(ranges),(name,log.read_text(),ranges)
            tree=digest_tree(out)
            if baseline is None:
                baseline=tree
                assert len(tree)>500 and any(k.endswith('/bin/php') for k in tree)
                if v=='8.1': assert any(k.endswith('.rws') for k in tree)
            assert tree==baseline,(name,[k for k in baseline.keys()|tree.keys() if tree.get(k)!=baseline.get(k)][:8])
            times.append([trial,name,took])
            print(name,took,len(tree),'entries',flush=True)
            shutil.rmtree(out)
        order.reverse()
    decoding=[]
    for i in range(3):
        kinds=['control','level15','window25','fast']
        shift=(i+sample)%len(kinds)
        for name in kinds[shift:]+kinds[:shift]:
            decoding.append([i,name,decode(parts,name)])
    result=dict(php=v,arch=arch,sample=sample,elapsed=times,decode=decoding,
                entries=len(baseline),bytes={k:p[0].stat().st_size for k,p in payload.items()},
                full=proof['sizes'],cap=proof['max_bytes'])
    Path('observations.json').write_text(json.dumps(result,indent=2)+'\n')
    print('EXTRACTION',json.dumps(result,separators=(',',':')))

proof=json.loads((kit/'proof.json').read_text())
v=proof['version']
entry=json.loads(Path('inputs.json').read_text())[v][arch]
assert proof['arch']==arch and entry['sha256']==proof['sha256']
assert sha(kit/'controller.sh')==entry['controller']
with tempfile.TemporaryDirectory(dir=os.environ['RUNNER_TEMP']) as tmp:
    extract(Path(tmp)/v)
