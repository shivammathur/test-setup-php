import os, subprocess, sys, time
base = sys.argv[1]
r, w = os.pipe()
os.dup2(w, 9)
os.close(w)
env = dict(os.environ, BASH_ENV=os.path.join(os.environ['GITHUB_WORKSPACE'], 'scripts/events.sh'))
with open(base+'.events', 'w') as out, os.fdopen(r, 'r') as pipe:
    start = time.monotonic()
    proc = subprocess.Popen(['bash', *sys.argv[2:]], env=env, pass_fds=(9,))
    os.close(9)
    for line in pipe:
        print('PROFILE %.6f' % (time.monotonic()-start), line.strip(), file=out, flush=True)
    status = proc.wait()
    total = time.monotonic()-start
    print('PROFILE %.6f done' % total, file=out)
with open(base+'.time','w') as f:
    print('%.3f' % total,file=f)
sys.exit(status)
