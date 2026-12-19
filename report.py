from pathlib import Path
import os, re, json
data={k:os.environ[k] for k in ['PHP_VERSION','IMAGE','VARIANT','BUILD','THREADS','TRIAL']}
for path in Path('reports').glob('*.seconds'):
    key=path.stem
    if not path.with_suffix('.ok').exists(): continue
    raw=path.with_suffix('.log').read_text()
    commands=[(float(t),cmd) for t,cmd in re.findall(r'^\++(\d+\.\d+) [^ ]+: (.+)$',raw,re.M)]
    info={'total':float(path.read_text())}
    if commands: commands.append((commands[0][0]+info['total'],'exit'))
    for tag,pattern in [('curl','sudo curl'), ('extract','sudo tar -I'), ('merge','sudo LC_ALL'), ('apt','sudo apt-get check'), ('reload','sudo systemctl daemon-reload'), ('start','sudo systemctl start'), ('restart','sudo systemctl restart')]:
        info[tag]=round(sum(b-a for (a,c),(b,_) in zip(commands,commands[1:]) if c.startswith(pattern)),4)
    if path.with_suffix('.args').read_text().split()[0] in ['fast.sh','candidate.sh','default-block.sh','ci-local.sh']:
        info['merge']=round(next(t for t,c in commands if c.startswith("sudo mv /var/lib/dpkg/status-orig")) - next(t for t,c in commands if c.startswith('sudo LC_ALL')),4)
        wait_i=next(i for i,l in enumerate(raw.splitlines()) if ' main:' in l and ': wait ' in l)
        lines=raw.splitlines()
        wait_begin=float(lines[wait_i].split()[0].lstrip('+'))
        wait_end=next(float(l.split()[0].lstrip('+')) for l in lines[wait_i+1:] if ' main:' in l)
        info['wait']=round(wait_end-wait_begin,5)
    info['repair']='sudo apt --fix-broken' in raw
    info['update']='sudo apt-get update' in raw
    info['after_transfer']=round(info['total']-info['curl'],4)
    data[key]=info
Path('reports/results.json').write_text(json.dumps(data,indent=2))
print('TIMES',json.dumps(data))
with open(os.environ['GITHUB_STEP_SUMMARY'],'a') as f:
    print('### Timings in seconds\n\n~~~json\n'+json.dumps(data,indent=2)+'\n~~~',file=f)
