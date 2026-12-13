"""Summarize foreground time without adding overlapping tar workers."""
from pathlib import Path
from collections import defaultdict
import json,sys,time

root=Path(sys.argv[1])
for _ in range(40):
    lines=(root/'events.tsv').read_text().splitlines()
    if lines and lines[-1].endswith('\tphase\tdone'): break
    time.sleep(.05)
else: raise RuntimeError('missing final installer marker')
events=[]
starts={}
workers={}
phases=defaultdict(float)
for line in lines:
    stamp,event,name=line.split('\t')
    stamp=float(stamp)
    if event=='phase': events.append((stamp,name))
    elif event=='begin': starts[name]=stamp
    elif event=='end':
        workers[name]=[starts.pop(name),stamp]
    else: raise ValueError(event)
for (begin,label),(end,_) in zip(events,events[1:]):
    phases[label]+=end-begin
assert not starts and {'base','ruby_probe','ruby_selection'}.issubset(workers)
required=['controller.start','extract.workers','runtime.start','controller.cleanup','bootstrap.cleanup']
assert all(n in phases for n in required),list(phases)
http=[]
for l in (root/'http.log').read_text().splitlines() if (root/'http.log').exists() else []:
    if not l.startswith('PROFILE '):continue
    _,kind,code,size,dns,tcp,tls,redirect,first,total,redirects=l.split()
    http.append(dict(kind=kind,status=int(code),bytes=int(size),dns=float(dns),connect=float(tcp),
                     tls=float(tls),redirect=float(redirect),first_byte=float(first),
                     body=round(float(total)-float(first),6),total=float(total),redirects=int(redirects)))
if any(row['kind']=='archive' for row in http):
    assert 'archive.sha256' in phases and 'archive.validate' in phases
origin=events[0][0]
duration=events[-1][0]-origin
overhead=sum(v for k,v in phases.items() if k.startswith('instrument.') or k=='bootstrap.prepare')
assert abs(sum(phases.values())-duration)<1e-5
result=dict(elapsed=round(duration,6),instrument=round(overhead,6),
            seconds={k:round(v,6) for k,v in phases.items()},
            workers={k:[round(a-origin,6),round(b-origin,6)] for k,(a,b) in workers.items()},http=http)
(root/'metrics.json').write_text(json.dumps(result,indent=2)+'\n')
print('Foreground phases in ms')
for name,duration in phases.items(): print(f'{name:<28}{duration*1000:10.1f}')
for name,(a,b) in workers.items(): print(f'Parallel tar {name:<12} {(b-a)*1000:10.1f} ms')
print('PROFILE_RESULT',json.dumps(result,separators=(',',':')))
