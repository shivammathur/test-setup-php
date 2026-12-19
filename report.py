from pathlib import Path
import os,json
from profile_install import read_profile
records=[]
for label in ['first']+list('12345678'):
    path=Path('reports')/label
    v=path.with_suffix('.codec').read_text().strip()
    stats=read_profile(path)
    line=path.with_suffix('.curl').read_text().strip().splitlines()[-1]
    _,status,size,redirects,ttfb,download=line.split()
    assert status=='200'
    row=dict(image=os.environ['IMAGE'],build=os.environ['BUILD'],order=int(os.environ['ORDER']),
             slot=label,variant=v,bytes=int(size),redirects=int(redirects),ttfb=float(ttfb),curl=float(download),**stats)
    print("INSTALL",json.dumps(row))
    records.append(row)
Path('reports/summary.json').write_text(json.dumps(records,indent=2))
with open(os.environ['GITHUB_STEP_SUMMARY'],'a') as out:
    print('Times in milliseconds\n\n|Run|Variant|Download and decode*|Extract|After extraction|Overall|\n|---|---|---:|---:|---:|---:|',file=out)
    for r in records:
        print('|{slot}|{variant}|'.format(**r)+'|'.join(str(round(r[k]*1000,1)) for k in ['download_or_decode','extract','after_extract','total'])+'|',file=out)
    print('\n*Decoding runs during download for decode and both. The other variants decode during extraction.',file=out)
