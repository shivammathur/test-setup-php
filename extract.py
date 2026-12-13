"""Compare extraction into private directories with exact tree checks."""
from pathlib import Path
import hashlib, json, os, platform, shutil, stat, subprocess, sys, tempfile, time

from cuts import layouts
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
    (d/'control.sh').write_text(patch(starter)+'\n')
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


def patch(src):
    # Only instrument these copies after validating the original controller.
    def sub(orig,new):
        nonlocal src
        assert src.count(orig)==1,orig
        src=src.replace(orig,new)
    # A worker reading part of the base can't use an inclusion file that
    # names other workers' records. Exclusions apply unchanged to any part.
    sub('if [ "$(wc -l < "$extract_inclusions")" -lt',
        'if [ -z "$FORCE_EXCLUSIONS" ] && [ "$(wc -l < "$extract_inclusions")" -lt')
    sub('extract_frame() {','extract_frame() {\n  local WORKER=$1')
    sub('  while IFS=$\'\\t\' read -r kegs start length; do',r'''
  if [ -n "$ASP_DIR" ]; then
    # Only a newly extracted Aspell keg has two writers. Its common
    # parents must exist before the two processes start.
    mkdir -p "$prefix/$ASP_DIR" || exit 1
  fi
  while IFS=$'\t' read -r kegs start length; do''')
    sub('  head -c "$base_bytes" "$archive" | extract_base -',r'''
  if [ -n "$SPLIT_BASE" ]; then
    while IFS=$'\t' read -r start length; do
      (
        WORKER=$start
        read_range "$start" "$length" | extract_base -
        statuses=("${PIPESTATUS[@]}")
        [ "${statuses[0]}" -eq 0 ] && [ "${statuses[1]}" -eq 0 ]
      ) &
      frame_pids+=("$!")
    done <<< "$SPLIT_BASE"
    base_bytes=$FIRST_BYTES
  fi
  head -c "$base_bytes" "$archive" | extract_base -''')
    return src

def combine(d,name,parts):
    base,aspell=layouts(v)[name]
    mapping={'base':base,'icu':'icu','aspell':aspell}
    file=d/(name+'.bin')
    plan=[]
    offsets={}
    extra=[]
    ranges=['1-1']
    aspdir=''
    with file.open('wb') as out:
        for part in parts:
            kind=part['kind']
            pieces=part['variants'][mapping[kind]]
            if kind=='aspell' and len(pieces)>1:
                aspdir=part['kegs'][0]+'/lib/aspell-0.60'
            for i,bit in enumerate(pieces):
                offset=out.tell()
                size=bit['bytes']
                offsets[str(offset)]=kind+str(i+1)
                if offset:
                    ranges.append(f'{offset}-{offset+size-1}')
                    if kind=='base':
                        extra.append(f'{offset}\t{size}')
                    else:
                        plan.append(' '.join(part['kegs'])+f'\t{offset}\t{size}')
                else:
                    first=size
                p=kit/bit['file']
                with p.open('rb') as stream:
                    shutil.copyfileobj(stream,out,length=1024*1024)
                assert out.tell()==offset+size
    if name=='control':
        actual=entry if len(parts)==len(proof['parts']) else entry['prefixes'][len(parts)-1]
        assert file.stat().st_size==actual['bytes'] and sha(file)==actual['sha256']
    args=dict(FORCE_EXCLUSIONS='1' if extra else '',SPLIT_BASE='\n'.join(extra),FIRST_BYTES=str(first),ASP_DIR=aspdir)
    return file,'\n'.join(reversed(plan)),ranges,offsets,args

def sequential(config,parts):
    # Use the exact same split bytes with the original number of workers,
    # to isolate parallelism from changes to the compression dictionary.
    file,_,_,_,_=config
    ranges=['1-1']
    offsets={'0':'base1'}
    plan=[]
    last=0
    base,aspell=layouts(v)['both' if v=='8.1' else 'base4']
    for p in parts:
        kind=p['kind']
        label={'base':base,'icu':'icu','aspell':aspell}[kind]
        total=sum(f['bytes'] for f in p['variants'][label])
        if last:
            offsets[str(last)]=kind+'1'
            ranges.append(f'{last}-{last+total-1}')
            plan.append(' '.join(p['kegs'])+f'\t{last}\t{total}')
        last+=total
    assert last==file.stat().st_size
    return file,'\n'.join(reversed(plan)),ranges,offsets,dict(FORCE_EXCLUSIONS='1',SPLIT_BASE='',FIRST_BYTES='',ASP_DIR='')

def measure(d,params,out):
    file,plan,ranges,offsets,args=params
    log=d/'ranges'
    log.write_text('')
    cmd=['/bin/bash','phase.sh',d/'control.sh','extract',file,out,d/'exclude',d/'managed-paths.txt',d/'package-kegs.txt',plan]
    env=dict(os.environ,**args,RANGE_LOG=str(log))
    t=time.monotonic_ns()
    starts={}
    ends={}
    with subprocess.Popen(cmd,stdout=subprocess.PIPE,text=True,env=env) as proc:
        for line in proc.stdout:
            now=round((time.monotonic_ns()-t)/1e9,6)
            if line.startswith('start '):
                _,offset,option=line.split()
                assert offset not in starts
                starts[offset]=now
                if offset=='0':filter_type=option
            elif line.startswith('end '):
                _,offset=line.split()
                assert offset in starts and offset not in ends
                ends[offset]=now
            else:print(line.rstrip())
        assert proc.wait()==0
    duration=round((time.monotonic_ns()-t)/1e9,6)
    assert starts.keys()==ends.keys()==offsets.keys(),(starts,ends,offsets)
    assert sorted(log.read_text().splitlines())==sorted(ranges),(str(file),ranges,log.read_text())
    return dict(t=duration,filter=filter_type,workers={offsets[k]:[starts[k],ends[k]] for k in starts})

def extract(d):
    parts=prepare(d,v,kit/'controller.sh')
    methods=list(layouts(v))
    for p in parts:
        for files in p['variants'].values():
            for f in files:
                assert sha(kit/f['file'])==f['sha']
    payload={k:combine(d,k,parts) for k in methods}
    payload['serial']=sequential(payload[methods[-1]],parts)
    payload['forceX']=(*payload['control'][:4],dict(payload['control'][4],FORCE_EXCLUSIONS='1'))
    methods.extend(['serial','forceX'])
    # Balanced starting positions and immediate predecessors.
    order=[methods[(i+sample-1)%6] for i in [0,1,5,2,4,3]]
    baseline=None
    elapsed=[]
    for turn in range(2):
        for name in order:
            tree=d/'tree'
            tree.mkdir()
            time.sleep(.6)
            row=measure(d,payload[name],tree)
            contents=digest_tree(tree)
            if baseline is None:
                baseline=contents
                assert len(contents)>500 and any(k.endswith('/bin/php') for k in contents)
                if v=='8.1': assert sum(k.endswith('.rws') for k in contents)>=125
            assert baseline==contents,(name,[k for k in baseline.keys()|contents.keys() if baseline.get(k)!=contents.get(k)][:4])
            row.update(method=name,repeat=turn)
            elapsed.append(row)
            print(name,row,flush=True)
            shutil.rmtree(tree)
        order.reverse()
    result=dict(php=v,arch=arch,sample=sample,elapsed=elapsed,entries=len(baseline),
                bytes={k:p[0].stat().st_size for k,p in payload.items()},full=proof['sizes'],cap=proof['max_bytes'])
    Path('observations.json').write_text(json.dumps(result,indent=2)+'\n')
    print('SPLIT',json.dumps(result,separators=(',',':')))

proof=json.loads((kit/'proof.json').read_text())
v=proof['version']
entry=json.loads(Path('inputs.json').read_text())[v][arch]
assert proof['arch']==arch and entry['sha256']==proof['sha256']
assert sha(kit/'controller.sh')==entry['controller']
with tempfile.TemporaryDirectory(dir=os.environ['RUNNER_TEMP']) as tmp:
    extract(Path(tmp)/v)
