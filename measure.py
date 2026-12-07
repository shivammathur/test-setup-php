import json
import os
import pathlib
import platform
import re
import subprocess
import time

from pathlib import Path

series = os.environ['SERIES']
first = os.environ['ORIGIN']
other = 'sury' if first == 'production' else 'production'
arch = platform.machine()
archive = next(Path('staged').glob(f'php_{series}-nts+*.tar.zst'))
tmp = Path(os.environ['RUNNER_TEMP'])
trace_env = tmp / 'bash-trace-prefix'
trace_env.write_text("PS4='+${EPOCHREALTIME} '\n")
env = {**os.environ, 'BASH_ENV': str(trace_env)}
for position, origin in enumerate([first, first, first, other, other, first]):
    archive.unlink()
    archive.symlink_to(Path('..', 'samples', origin, archive.name))
    with (tmp/'install-trace').open('w+') as log:
        start = time.monotonic()
        p = subprocess.run(['bash','-x','staged/install.sh',series,'release','nts'], env=env, stdout=log, stderr=subprocess.STDOUT)
        elapsed = time.monotonic()-start
        log.seek(0)
        trace = log.read()
    if p.returncode:
        raise RuntimeError(trace[-4000:])
    assert 'GET /'+archive.name+' HTTP/1.1" 200' in (tmp/'cache-http.log').read_text()
    version = subprocess.check_output(['/usr/bin/php'+series,'-n','-r','echo PHP_VERSION;'],text=True)
    assert version.startswith(series+'.')
    commands = [(float(t),c) for t,c in re.findall(r'^\++([0-9]+\.[0-9]+) (.+)$',trace,re.M)]
    stages = {}
    for (start,cmd),(end,_) in zip(commands,commands[1:]):
        for label,prefix in [('tar','sudo tar -I'),('merge','sudo LC_ALL=C.UTF-8 python3'),('reload','sudo systemctl daemon-reload'),('fpm','sudo systemctl start'),('apt','sudo apt-get check')]:
            if cmd.startswith(prefix): stages[label] = round(end-start,3)
    check = lambda cmd: any(c.startswith(cmd) for _,c in commands)
    data=dict(php=series,arch=arch,source=origin,first=first,position=position,trial=os.environ['TRIAL'],
              seconds=round(elapsed,3),bytes=archive.stat().st_size,apt_update=check('sudo apt-get update'),
              apt_repair=check('sudo apt --fix-broken'),apt_check=check('sudo apt-get check'),stages=stages)
    if data['apt_repair']:
        block = trace.split('sudo apt --fix-broken install -y', 1)[-1].split('fix_redis_linking', 1)[0]
        print('REPAIR', series, arch, first, position, origin, block[:7500], flush=True)
    assert data['apt_check']
    print('PERF '+json.dumps(data),flush=True)
    with open(os.environ['GITHUB_STEP_SUMMARY'],'a') as f: print(json.dumps(data),file=f)
