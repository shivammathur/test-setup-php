from pathlib import Path
import json, os, re
records=[]
for label in ['first','1','2','3','4','5','6']:
    path=Path('reports')/label
    def read(ext):
        return path.with_suffix('.'+ext).read_text().strip()
    trace=read('trace')
    codec=read('codec')
    start,end=map(float,read('time').split())
    cmd=[(float(t),c) for t,c in re.findall(r'^\++(\d+\.\d+) [^ ]+: (.+)$',trace,re.M)]
    def mark(prefix):
        return next(t for t,c in cmd if c.startswith(prefix))
    _,status,size,redirects,ttfb,download=read('curl').split()
    assert status=='200' and int(redirects)>0
    assert trace.count('sudo curl ')==1 and trace.count('sudo tar -I ')==1
    assert ('tar -I zstd ' in trace)==(codec=='stock')
    assert 'sudo apt-get check' in trace
    transfer=mark('status_code=200')-mark('sudo curl ')
    extract=mark('merge_pid=')-mark('sudo tar -I ')
    total=end-start
    assert 0<float(ttfb)<=float(download) and 0<extract<total and total>transfer
    row=dict(image=os.environ['IMAGE'],build=os.environ['BUILD'],order=int(os.environ['ORDER']),
             slot=label,codec=codec,bytes=int(size),redirects=int(redirects),
             reload='sudo systemctl daemon-reload' in trace,ttfb=float(ttfb),curl=float(download),
             transfer=round(transfer,6),extract=round(extract,6),
             rest=round(total-transfer-extract,6),total=round(total,6))
    main={c.split()[0]:float(t) for t,c in re.findall(r'^\+(\d+\.\d+) main:\d+: (.+)$',trace,re.M)}
    points=[start,mark('sudo curl '),mark('status_code=200'),mark('sudo tar -I '),mark('merge_pid='),
            main['fix_service'],main['wait'],main['fix_list'],main['fix_packages'],main['fix_redis_linking'],end]
    parts=['init','transfer','pre_extract','extract','alternatives','fpm','merge_wait','apt_sources','packages','redis']
    row.update({k:round(b-a,6) for k,a,b in zip(parts,points,points[1:])})
    row['merge_overlapped']=round(mark('sudo mv /var/lib/dpkg/status-orig')-mark('sudo LC_ALL='),6)
    row['apt_update']='sudo apt-get update' in trace
    row['apt_repair']='sudo apt --fix-broken' in trace
    row['body']=round(float(download)-float(ttfb),6)
    print('MEASURE',json.dumps(row))
    records.append(row)
for offset in [1,4]:
    assert {r['codec'] for r in records[offset:offset+3]}=={'stock','p19','p20'}
Path('reports/summary.json').write_text(json.dumps(records,indent=2))
with open(os.environ['GITHUB_STEP_SUMMARY'],'a') as out:
    print('Times in milliseconds\n\n|Run|Codec|Bytes|Download|Extract|Overall|\n|---|---|---:|---:|---:|---:|',file=out)
    for r in records:
        print('|{slot}|{codec}|{bytes}|'.format(**r)+'|'.join(str(round(r[k]*1000,1)) for k in ['transfer','extract','total'])+'|',file=out)
