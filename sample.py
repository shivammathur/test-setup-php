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
begin=starts['receipts']
end=starts['tap.finalize']
assert begin <= a <= b <= end and d<=starts['homebrew.scan']
overlap=os.environ['TREATMENT']!='control'
if not overlap: assert a>=starts['runtime.verify']
times={'init':between('controller.inputs','homebrew.scan'),'probe':d-c,
       'finish':between('receipts','tap.finalize'),'smoke':b-a,
       'total':metrics['elapsed']-metrics['instrument'],'runtime_wait':between('runtime.verify','dependencies.wait'),
       'hidden_runtime':max(0,min(b,starts['runtime.verify'])-a),
       'post_extract':between('tap.install','tap.finalize')}

arch=os.uname().machine
version=subprocess.check_output(['php','-n','-r','echo PHP_VERSION;'],text=True)
line=f'Installed PHP {version} (release, nts, {arch}) from php_{v}-nts-release+darwin_{arch}.tar.zst'
assert (root/'install.log').read_text().splitlines().count(line)==1,line
print(line)
if os.environ['TREATMENT']=='guarded':
    start,end=metrics['workers']['early_links']
    assert begin<=start<=end<=a
    times['early_links']=end-start
else:times['early_links']=0
data={'times':times,'details':metrics,'treatment':os.environ['TREATMENT'],'trial':trial,
      'php':v,'arch':arch,'message':line}
Path('observations.json').write_text(json.dumps(data,indent=2)+'\n')
print('RUNTIME',json.dumps(data,separators=(',',':')))
