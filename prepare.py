from pathlib import Path
import hashlib, itertools, os, subprocess

Path('reports').mkdir()
base=Path('install.sh').read_text()
assert hashlib.sha256(base.encode()).hexdigest()=='c98d05d70ab7f84de29ce1665bc485e6c7dc3426e4a733d7854e9646c6f03d0a'
codecs=('stock','p19','p20')
order=list(itertools.permutations(codecs))[int(os.environ['ORDER'])]
key=os.environ['IMAGE']+'-'+os.environ['BUILD']
Path('reports/order').write_text('\n'.join((order[-1],)+order+order[1:]+order[:1])+'\n')
get_line=next(l for l in base.splitlines() if l.startswith('  get /tmp/'))
tag=Path('sample-tag').read_text().strip()
for codec in codecs:
    asset=f'{codec}-{key}.tar.zst'
    url=f'https://github.com/shivammathur/test-setup-php/releases/download/{tag}/{asset}'
    script=base.replace(get_line,'  get /tmp/"$tar_file" "'+url+'" || exit 1')
    script=script.replace('-w "%{http_code}"',r'-w "%{http_code}%{stderr}\nCURLSTATS %{http_code} %{size_download} %{num_redirects} %{time_starttransfer} %{time_total}\n"')
    if codec!='stock':
        assert script.count('tar -I zstd ')==1
        script=script.replace('tar -I zstd ',"tar -I 'pzstd -p 4 -q' ")
    dst=Path(codec+'.sh')
    dst.write_text(script)
    subprocess.run(['bash','-n',dst],check=True)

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
