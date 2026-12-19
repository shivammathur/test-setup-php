from pathlib import Path
import hashlib, json, os, random, shutil, statistics, subprocess, time

os_name=os.environ['OS']
v=os.environ['SERIES']
report={'os':os_name,'version':v,'cores':len(os.sched_getaffinity(0)),'pzstd':shutil.which('pzstd'),'raw':Path('original.tar').stat().st_size,'published':Path('published.tar.zst').stat().st_size}
def run(cmd):
    t=time.perf_counter()
    subprocess.run(cmd, check=True,stdout=subprocess.DEVNULL)
    return round(time.perf_counter()-t,5)

def tests(commands, repeats, before=lambda:None, after=lambda:None):
    times={k:[] for k in commands}
    random.seed(1345)
    for i in range(repeats):
        order=list(commands)
        random.shuffle(order)
        for k in order:
            before()
            times[k].append(run(commands[k]))
            after()
    for k,ts in times.items():
        report[k]=round(statistics.median(ts),5)
        print(k,report[k],ts,flush=True)
    return times

status=Path('var/lib/dpkg/status-orig')
script=Path('usr/sbin/merge_status')
script.write_text(script.read_text().replace('/var/lib/dpkg/','var/lib/dpkg/'))
def setup():
    shutil.copyfile('/var/lib/dpkg/status',status)
setup()
run(['/usr/bin/python3',str(script)])
expected=status.read_bytes()
def cmp():
    assert status.read_bytes()==expected
report['status_hash']=hashlib.sha256(expected).hexdigest()
py='/usr/bin/python3'
cmds={'python':[py,str(script)],'no_site':['env','PYTHONPATH=/usr/lib/python3/dist-packages',py,'-S',str(script)]}
raw=tests(cmds,12,setup,cmp)
raw.update(tests({'startup':[py,'-c','pass'],'apt_import':[py,'-c','import apt_pkg']},8))
Path('reports/python.json').write_text(json.dumps(raw))

archives={'published':'published.tar.zst'}
if shutil.which('pzstd'):
    report['compress19']=run(['pzstd','-q','-p','4','-19','-o','parallel.tar.zst','original.tar'])
    archives['parallel']='parallel.tar.zst'
    report['parallel']=Path('parallel.tar.zst').stat().st_size
    for method in ['pzstd','zstd']:
        subprocess.run(['bash','-o','pipefail','-c',method+' -dcq parallel.tar.zst | cmp - original.tar'],check=True)
    subprocess.run(['bash','-o','pipefail','-c','pzstd -dcq published.tar.zst | cmp - original.tar'],check=True)
    shutil.copy('parallel.tar.zst','truncated.tar.zst')
    with open('truncated.tar.zst','rb+') as f: f.truncate(f.seek(0,2)-40000)
    report['reject_truncated']=subprocess.run(['pzstd','-qdc','truncated.tar.zst'],stdout=subprocess.DEVNULL).returncode!=0
for key,path in archives.items():
    subprocess.run(['zstd','-lv',path],check=True)
    with open('reports/'+key+'.entries','wb') as out: subprocess.run(['tar','-I','zstd','-tf',path],stdout=out,check=True)
if 'parallel' in archives:
    assert Path('reports/parallel.entries').read_bytes()==Path('reports/published.entries').read_bytes()

cmds={'decode':['zstd','-qdc','published.tar.zst'],'decode_T0':['zstd','-qdc','-T0','published.tar.zst']}
if 'parallel' in archives:
    cmds.update({'decode_parallel':['pzstd','-p','4','-qdc','parallel.tar.zst'],'decode_old_pzstd':['pzstd','-p','4','-qdc','published.tar.zst']})
raw.update(tests(cmds,4))
cmds={'standard':['tar','-I','zstd','-xf','published.tar.zst','-C','output'],
      'block':['tar','-b','256','-I','zstd','-xf','published.tar.zst','-C','output'],
      'pipe':['bash','-o','pipefail','-c','zstd -qdc published.tar.zst | tar -xf - -C output'],
      'raw_tar':['tar','-xf','original.tar','-C','output']}
if 'parallel' in archives:
    cmds.update({'old_pzstd':['tar','-I','pzstd -p 4 -q','-xf','published.tar.zst','-C','output'],
                 'parallel_tar':['tar','-I','pzstd -p 4 -q','-xf','parallel.tar.zst','-C','output'],
                 'standard_new':['tar','-I','zstd','-xf','parallel.tar.zst','-C','output']})
def reset():
    if Path('output').exists(): shutil.rmtree('output')
    Path('output').mkdir()
raw.update(tests(cmds,5,reset))
Path('reports/trials.json').write_text(json.dumps(raw,indent=2))
Path('reports/profile.json').write_text(json.dumps(report,indent=2))
print('PROFILE',json.dumps(report),flush=True)
