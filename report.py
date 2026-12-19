from pathlib import Path
import os, re, json
root=Path('reports')
rows=[]
order=(root/'order').read_text().splitlines()
for i,variant in enumerate(order):
    k='first' if i==0 else str(i)
    prefix=root/k
    def read(s): return prefix.with_suffix('.'+s).read_text().strip()
    assert read('codec')==variant
    start,end=map(float,read('time').split())
    text=read('trace')
    events=sorted((float(t),c) for t,c in re.findall(r'^\++(\d+\.\d+) [^: ]+:\d+: (.+)$',text,re.M))
    def at(cmd,default=None):
        return next((t for t,c in events if c.startswith(cmd)),default)
    payload_end=at(('sudo LC_ALL=', 'merge_pid=', 'merge_status', 'fix_alternatives'))
    tar=at('sudo tar ')
    curl=at('sudo curl ')
    cp=at('sudo cp /var/lib/dpkg/status ')
    stage=at('sudo mktemp -d ')
    move=at('sudo python3 -IS ')
    cleanup=at('sudo rm -rf -- /.php-ubuntu.')
    if variant=='asyncstage':
        cleanup=at('cleanup_pid=')
    moves=cross=None
    if variant in ('asyncstage','exchange'):
        assert stage<=move<=cleanup<=payload_end
        moves,cross=map(int,re.search(r'^PLACEMENT (\d+) (\d+)',read('output'),re.M).groups())
    payload_start=min(t for t in (stage,cp,curl,tar) if t)
    streamed=variant in ['direct','asyncstage','exchange']
    mode='fresh' if not i else 'download'
    assert curl
    assert 0<start<=payload_start<=tar<=payload_end<=end
    assert 'sudo apt-get check' in text
    size=redirects=ttfb=transfer=None
    if curl:
        _,code,size,redirects,ttfb,transfer=read('curl').splitlines()[-1].split()
        assert code=='200'
        size,redirects,ttfb,transfer=int(size),int(redirects),float(ttfb),float(transfer)
    row=dict(image=os.environ['IMAGE'],build=os.environ['BUILD'],order=int(os.environ['ORDER']),
             slot=i,mode=mode,variant=variant,streamed=streamed,bytes=size,redirects=redirects,
             attempts=text.count('sudo curl '),ttfb=ttfb,curl=transfer,
             startup=round(payload_start-start,6),payload=round(payload_end-payload_start,6),
             move=round(cleanup-move,6) if move else None,cleanup=round(payload_end-cleanup,6) if cleanup and variant!='asyncstage' else None,
             moves=moves,cross=cross,until_placed=round(move-payload_start,6) if move else None,
             separate_extract=None if streamed else round(payload_end-tar,6),
             post=round(end-payload_end,6),total=round(end-start,6),
             setup_php=float((root/'setup.seconds').read_text()) if not i else None,
             reload='sudo systemctl daemon-reload' in text,
             update='sudo apt-get update' in text,repair='sudo apt --fix-broken' in text)
    assert not i or read('installed')==(root/'first.installed').read_text().strip()
    rows.append(row)
    print('INSTALL',json.dumps(row))
(root/'summary.json').write_text(json.dumps(rows,indent=2))
with open(os.environ['GITHUB_STEP_SUMMARY'],'a') as f:
    print('Times in milliseconds. The payload column includes preparation, transfer and extraction. Curl overlaps tar for streamed installs.',file=f)
    print('\n|Mode|Variant|Curl|Payload|Move and cleanup*|After extraction|Installer|Setup PHP|\n|---|---|---:|---:|---:|---:|---:|---:|',file=f)
    for r in rows:
        r['placement']=r['move']+r['cleanup'] if r['cleanup'] else None
        vals=[str(round(r[k]*1000,1)) if r[k]!=None else '' for k in ('curl','payload','placement','post','total','setup_php')]
        print('|{mode}|{variant}|'.format(**r)+'|'.join(vals)+'|',file=f)
    print('\n*Included in payload time. With concurrent cleanup, setup waits for the cleanup process and the total includes both.',file=f)
