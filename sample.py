import os,json,sys
from pathlib import Path
root=Path(sys.argv[1])
m=json.loads((root/'metrics.json').read_text())
p=m['seconds']
w=m['workers']
a,b=w['ruby_probe']
c,d=w['ruby_selection']
assert a<b and c<d
if os.environ['TREATMENT']=='preflight':
    assert b<=c and 'ruby.join' in p and 'ruby.spawn' in p
else:
    assert c<=a and b<=d
assert len([h for h in m['http'] if h['kind']=='archive'])==1
overhead=p.get('ruby.join',0)+p.get('ruby.spawn',0)
result=dict(php=os.environ['PHP_VERSION'],arch=os.uname().machine,trial=int(os.environ['TRIAL']),
            treatment=os.environ['TREATMENT'],reused='reused' in w,probe=b-a,selection=d-c,
            join=p.get('ruby.join',0),spawn=p.get('ruby.spawn',0),init=p['controller.inputs'],
            effective=p['controller.inputs']+overhead,download=p['archive.download'],
            elapsed=m['elapsed']-m['instrument'],details=m)
Path('observations.json').write_text(json.dumps(result,indent=2)+'\n')
print('PROBE',json.dumps(result,separators=(',',':')))
