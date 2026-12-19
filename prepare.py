from pathlib import Path
import hashlib, os, subprocess

Path('reports').mkdir()
def load(name, digest):
    data=Path(name+'.sh').read_bytes()
    assert hashlib.sha256(data).hexdigest()==digest
    return data.decode()

initial=load('published', '7bc5bfea71696b0927367eb887e2710d44c6f17216fbd47add5a4cb181543e99')
merge=load('previous', 'c98d05d70ab7f84de29ce1665bc485e6c7dc3426e4a733d7854e9646c6f03d0a')
optimized=load('candidate', 'e3f8536fef0406ceec3be5af6d89de178b13173870cc33ef257dbd8b6aa19bd1')
stream=Path('stream.sh').read_text()
assert stream[stream.index('merge_status()'):]==optimized[optimized.index('merge_status()'):]
# Apply the direct download only, retaining original tar settings and serial setup.
direct=stream[:stream.index('}\n\nmerge_status()')].replace(' -b 256','').replace(' --exclude=var/lib/dpkg/status','')
direct=direct.rstrip()+' || exit 1\n'+initial[initial.index('  sudo LC_ALL='):]
direct=direct.replace('\ninstall\nfix_alternatives','\ninstall || exit 1\nfix_alternatives')
block=initial.replace('tar -I zstd -xf','tar -I zstd -b 256 -xf')
service=block[:block.index('fix_service()')]+optimized[optimized.index('fix_service()'):optimized.index('fix_packages()')]+block[block.index('fix_packages()'):]
online={'initial':initial,'direct':direct,'optimized':optimized,'stacked':stream}
local={'base':initial,'record':block,'fpm':service,'merge':merge,'current':optimized}
n=int(os.environ['ORDER'])
# Every variant appears once in each position and with each predecessor.
def rotate(names,positions):
    return [list(names)[(n+i)%len(names)] for i in positions]
order=rotate(online,[1,2,0,3])
cached=rotate(local,[0,1,4,2,3]) if n>=4 else []
Path('reports/order').write_text('\n'.join([list(online)[n%4]]+order+order[::-1]+cached+cached[::-1])+'\n')
stats=r' -w "%{stderr}\nCURLSTATS %{http_code} %{size_download} %{num_redirects} %{time_starttransfer} %{time_total}\n"'
for name,script in (online|local).items():
    if name in local:
        script=''.join(l for l in script.splitlines(True) if '/releases/' not in l)
    elif name in ('initial','optimized'):
        script=script.replace(' -w "%{http_code}"',stats.replace('%{stderr}','%{http_code}%{stderr}'))
    else:
        script=script.replace('curl -fsSL','curl -fsSL'+stats)
    dest=Path(name+'.sh')
    dest.write_text(script)
    subprocess.run(['bash','-n',dest],check=True)

p=Path('setup-php/src/scripts/unix.sh')
text=p.read_text()
needle='  get -q -e /tmp/install.sh '
assert text.count(needle)==1
replacement='''  if [ "$repo" = php-ubuntu ]; then
    bash "$GITHUB_WORKSPACE/time.sh" first "${args[@]}"
    return $?
  fi
'''
p.write_text(text.replace(needle,replacement+needle))

# Time the full setup-php action on fresh runners in addition to Bash installer time.
action=Path('setup-php/action.yml')
assert action.read_text().count('dist/index.js')==1
action.write_text(action.read_text().replace('dist/index.js','dist/timed.cjs'))
Path('setup-php/dist/timed.cjs').write_text("""const start = process.hrtime.bigint();
process.on('exit', () => require('node:fs').writeFileSync(process.env.GITHUB_WORKSPACE + '/reports/setup.seconds', String(Number(process.hrtime.bigint() - start) / 1e9)));
import('./index.js');
""")
