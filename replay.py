from pathlib import Path
import hashlib, json, os, stat, subprocess, sys, tempfile, time
root=Path(os.environ['RUNNER_TEMP'])
archive=root/'input.tar.zst'
def digest(file):
    value=hashlib.sha256()
    with file.open('rb') as stream:
        for block in iter(lambda: stream.read(1024*1024),b''):value.update(block)
    return value.hexdigest()
def inventory(path):
    result={}
    for parent,dirs,files in os.walk(path):
        for name in dirs+files:
            item=Path(parent)/name
            mode=item.lstat().st_mode
            if stat.S_ISLNK(mode): value=os.readlink(item)
            elif stat.S_ISREG(mode): value=digest(item)
            elif stat.S_ISDIR(mode): value=''
            else: raise ValueError(item)
            result[str(item.relative_to(path))]=(mode,value)
    return result
valid={179103144: 'd3a23e6a40d892ad453ef2b85fa85352f2f19f4071e6016ea96c9bc374a15042', 166041259: 'e59ed7e5daef7e3d16f7476998e3a5456d39386abd2764d2d6e1ed9c63b61b7e', 178909718: '42458e89df4017befd394a5089fa4dc2b520cd797922d195acab198f24c1f947', 166055328: '1a23a9702c9135a114b394a42ad665577a1f5aac4b4e1b58a9d7933f24254fa2'}
assert digest(archive)==valid[archive.stat().st_size]
plan=(root/'plan').read_text()
# Balance position and immediate predecessor on every four hosts.
readers = ['serial','current','seek','curl']
i = int(sys.argv[1])-1
if i >= 4: readers[1],readers[2] = readers[2],readers[1]
order = [readers[(i+j)%4] for j in (0,1,3,2)]
print('ORDER',*order,'BYTES',archive.stat().st_size,flush=True)
with tempfile.TemporaryDirectory(dir=root) as tmp:
    timings={}
    for method in order:
        dest=Path(tmp)/method
        dest.mkdir()
        command=['/bin/bash',root/('extract-'+method+'.sh'),archive,dest,root/'excludes',root/'paths',root/'kegs',plan]
        start=time.monotonic()
        subprocess.run(command,check=True)
        timings[method]=round(time.monotonic()-start,5)
        print('REPLAY',method,timings[method],flush=True)
    baseline=inventory(Path(tmp)/'serial')
    assert len(baseline)>1000 and any(k.startswith('Cellar/aspell/') for k in baseline)
    for method in ['current','seek','curl']:
        assert inventory(Path(tmp)/method)==baseline,method
    print('MATCH',len(baseline),json.dumps(timings),flush=True)
