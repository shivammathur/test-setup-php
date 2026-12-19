import os,re,json
from pathlib import Path
root=Path('reports')
data={k:os.environ[k] for k in ['PHP_VERSION','VARIANT','BUILD','THREADS','IMAGE','TRIAL']}
data['setup']=float((root/'setup.seconds').read_text())
for f in root.glob('*.time'):
    start,end=map(float,f.read_text().split())
    lines=f.with_suffix('.trace').read_text()
    data[f.stem]=dict(total=round(end-start,6),
        attempts=len(re.findall(r': (?:sudo )?curl ',lines)),
        repair='sudo apt --fix-broken' in lines,
        reload='systemctl daemon-reload' in lines)
assert data['first']['attempts']>=1
assert data['setup']>=data['first']['total']>0
(root/'summary.json').write_text(json.dumps(data,indent=2))
print('INSTALL',json.dumps(data))
