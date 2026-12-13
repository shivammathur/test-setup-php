import json,os,sys,time,subprocess,random
from pathlib import Path
root=Path(sys.argv[1])
v=os.environ['PHP_VERSION']
trial=int(os.environ['TRIAL'])
metrics=json.loads((root/'metrics.json').read_text())
assert all(name in metrics['workers'] for name in ['first_php','ruby_probe','base'])
starts={}
for line in (root/'events.tsv').read_text().splitlines():
    t,event,key=line.split('\t')
    if event=='phase':
        if not starts: origin=float(t)
        starts[key]=float(t)-origin
def between(a,b):
    return round(starts[b]-starts[a],6)
a,b=metrics['workers']['first_php']
c,d=metrics['workers']['ruby_probe']
begin=starts['homebrew.receipts']
end=starts['homebrew.finalize']
assert begin <= a <= b <= end and d<=starts['homebrew.scan']
overlap=os.environ['TREATMENT']=='overlap'
if not overlap: assert a>=starts['runtime.verify']
times={'init':between('controller.inputs','homebrew.scan'),'probe':d-c,
       'finish':between('homebrew.receipts','homebrew.finalize'),'smoke':b-a,
       'total':metrics['elapsed']-metrics['instrument'],'runtime_wait':between('runtime.verify','dependencies.wait'),
       'probe_overlap':max(0,min(d,starts['homebrew.scan'])-c),
       'hidden_runtime':max(0,min(b,starts['runtime.verify'])-a),
       'post_extract':between('homebrew.tap','homebrew.finalize')}
def replay():
    kinds=['control','lean','init','both']
    random.Random(trial+int(v[-1])).shuffle(kinds)
    controls={}
    rows=[]
    for repeat in range(4):
        for method in kinds[repeat:]+kinds[:repeat]:
            dest=root/f'{method}-{repeat}'
            dest.mkdir()
            env=dict(os.environ,OUT=str(dest),PHP_DARWIN_OMITTED_KEGS=(root/'omit').read_text())
            args=['/bin/bash',root/('replay-'+method+'.sh'),v,'release','nts',root/'payload.tar.zst']
            started=time.monotonic_ns()
            subprocess.run(args,env=env,check=True)
            elapsed=(time.monotonic_ns()-started)/1e9
            for path in ['result','roots']:
                raw=(dest/path).read_bytes()
                assert raw==controls.setdefault(path,raw) and raw,(method,path)
            rows.append([method,repeat,elapsed])
    print('Ruby selection and extraction plan',controls['result'].decode())
    return rows
data={'times':times,'details':metrics,'treatment':os.environ['TREATMENT'],'trial':trial,
      'php':v,'arch':os.uname().machine,'replay':replay()}
Path('observations.json').write_text(json.dumps(data,indent=2)+'\n')
print('OBSERVATION',json.dumps(data,separators=(',',':')))
