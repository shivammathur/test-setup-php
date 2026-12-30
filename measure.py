import os, resource, subprocess, tempfile, time
from pathlib import Path

# Read-only comparison. No extracted program is executed or installed.
root = 'Cellar/aspell/0.60.8.3_1'
read = "/usr/bin/curl -q --proto '=file' -fsS --range 40379317-166806109 file:///dev/fd/0 < release.tar.zst"
tar = "tar --ignore-zeros -xkmpf - --no-same-owner --numeric-owner -C \"$DEST\" " + root
operations = [
    ('hash', '/usr/bin/openssl dgst -sha256 aspell.zst'),
    ('local_read', read),
    ('decode', read + ' | zstd -qdc'),
    ('tar_stdout', read + ' | tar --ignore-zeros -xOf - ' + root),
    ('extract', read + ' | ' + tar),
    ('external_zstd', read + ' | zstd -qdc | ' + tar)
]
def usage():
    r = resource.getrusage(resource.RUSAGE_CHILDREN)
    return r.ru_utime, r.ru_stime
def measure(label, command, rep):
    with tempfile.TemporaryDirectory(dir=os.environ['RUNNER_TEMP']) as temp:
        env = dict(os.environ, DEST=temp)
        u, s = usage()
        t = time.monotonic()
        subprocess.run(['/bin/bash', '-eo', 'pipefail', '-c', command], env=env, check=True, stdout=subprocess.DEVNULL)
        elapsed = time.monotonic()-t
        user, system = usage()
        if label in ('extract','external_zstd'):
            tree=Path(temp)/root
            members=[p for p in tree.rglob('*') if p.is_symlink() or not p.is_dir()]
            size=sum(p.stat().st_size for p in members if not p.is_symlink())
            print('FILES',label,len(members),size,flush=True)
            assert len(members)==760 and size==445240746
        print('LOCAL',rep,label,'%.6f %.6f %.6f'%(elapsed,user-u,system-s),flush=True)
for rep in range(1,3):
    order=operations if (rep + int(os.environ['SAMPLE']))%2==0 else list(reversed(operations))
    for op in order:measure(*op,rep)
