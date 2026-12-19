from pathlib import Path
import hashlib, itertools, os, subprocess

Path('reports').mkdir()
base=Path('install.sh').read_text()
assert hashlib.sha256(base.encode()).hexdigest()=='c98d05d70ab7f84de29ce1665bc485e6c7dc3426e4a733d7854e9646c6f03d0a'
codecs=('base','decode','post','both')
n=int(os.environ['ORDER'])
order=tuple(codecs[(n+i)%4] for i in (1,2,0,3))
Path('reports/order').write_text('\n'.join((codecs[n],)+order+tuple(reversed(order)))+'\n')
base=base.replace('-w "%{http_code}"',r'-w "%{http_code}%{stderr}\nCURLSTATS %{http_code} %{size_download} %{num_redirects} %{time_starttransfer} %{time_total}\n"')
for codec in codecs:
    script=base
    if codec in ('decode','both'):
        script=script[:script.index('  for link in')]+r'''  set -o pipefail
  raw_tar=$(mktemp /dev/shm/php-tar.XXXXXXXX)
  trap 'rm -f "$raw_tar"' EXIT
  for link in "${links[@]}"; do
    if sudo curl -fsSL -w "%{stderr}\nCURLSTATS %{http_code} %{size_download} %{num_redirects} %{time_starttransfer} %{time_total}\n" "$link" |
      sudo tee "$file_path" | zstd -qdc >"$raw_tar"; then
      return 0
    fi
  done
  exit 1
''' + script[script.index('}\n\ninstall()'):]
        script=script.replace('tar -I zstd -b 256 -xf /tmp/"$tar_file"', 'tar -b 256 -xf "$raw_tar"')
    if codec in ('post','both'):
        script=script.replace('\nfix_service\nwait "$merge_pid"','\nfix_service &\nservice_pid=$!\nwait "$merge_pid"')
        script=script.replace('    sudo apt --fix-broken','    wait "$service_pid"\n    sudo apt --fix-broken')
        script=script.replace('\nfix_packages\nfix_redis_linking','\nfix_packages\nwait "$service_pid"\nfix_redis_linking')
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
