import json, os, pathlib, platform, re, subprocess, sys, time
from pathlib import Path
series=os.environ['SERIES']
arch=platform.machine()
archive=next(Path('staged').glob(f'php_{series}-nts+*.tar.zst'))
with open(os.environ['RUNNER_TEMP']+'/install-trace','w+') as log:
    start=time.monotonic()
    p=subprocess.run(['bash','-x','staged/install.sh',series,'release','nts'],stdout=log,stderr=subprocess.STDOUT)
    elapsed=time.monotonic()-start
    log.seek(0)
    trace=log.read()
if p.returncode: print(trace[-4000:]); sys.exit(p.returncode)
http=Path(os.environ['RUNNER_TEMP']+'/cache-http.log').read_text()
assert 'GET /'+archive.name+' HTTP/1.1" 200' in http
semver=subprocess.check_output(['/usr/bin/php'+series,'-n','-r','echo PHP_VERSION;'],text=True)
assert semver.startswith(series+'.')
check=lambda pattern:bool(re.search(pattern,trace,re.M))
data=dict(php=series,arch=arch,source=os.environ['ORIGIN'],trial=os.environ['TRIAL'],seconds=round(elapsed,3),bytes=archive.stat().st_size,apt_update=check(r'^\+ sudo apt-get update'),apt_repair=check(r'^\+ sudo apt --fix-broken'),apt_check=check(r'^\+ sudo apt-get check'),semver=semver)
print('PERF '+json.dumps(data,sort_keys=True))
with open(os.environ['GITHUB_STEP_SUMMARY'],'a') as f: print(json.dumps(data),file=f)
if data['trial']=='1':
    module_text=subprocess.check_output(['/usr/bin/php'+series,'-n','-m'],text=True)
    static={x.lower().strip() for x in module_text.splitlines() if x and not x.startswith('[')}
    archive_list=subprocess.check_output(['tar','-I','zstd','-tf',str(archive)],text=True)
    shared={m.group(1) for path in archive_list.splitlines() if (m:=re.fullmatch(r'(?:\./)?usr/lib/php/[0-9]+/([^/]+)\.so',path))}
    print('MODULES '+json.dumps(dict(php=series,arch=arch,source=data['source'],static=sorted(static),shared=sorted(shared))))
