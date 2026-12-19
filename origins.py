import os,json,re,subprocess,hashlib
from pathlib import Path
file=Path(Path('reports/first.file').read_text().strip()).name
expected=next(s.split()[0] for s in Path('archives.sha256').read_text().splitlines() if s.endswith('  '+file))
links=re.findall(r'"(https://[^"]+/\$tar_file)"',Path('install.sh').read_text())[:3]
assert len(links)==3
names=['github','php-ubuntu','setup-php']
order=int(os.environ['ORDER'])%3
data=[]
out=Path(os.environ['RUNNER_TEMP'])/'origin-sample'
for j in list(range(order,3))+list(range(order)):
    url=links[j].replace('$tar_file',file)
    r=subprocess.run(['curl','-fsSL','--max-time','25','--connect-timeout','7','-o',str(out),'-w','%{http_code} %{size_download} %{time_starttransfer} %{time_total}',url],text=True,stdout=subprocess.PIPE)
    status,size,ttfb,elapsed=r.stdout.split()
    valid=False
    if r.returncode==0:
        valid=hashlib.sha256(out.read_bytes()).hexdigest()==expected
    out.unlink(missing_ok=True)
    row=dict(image=os.environ['IMAGE'],build=os.environ['BUILD'],order=int(os.environ['ORDER']),source=names[j],code=status,bytes=int(size),ttfb=float(ttfb),seconds=float(elapsed),valid=valid)
    print('ORIGIN',json.dumps(row))
    data.append(row)
Path('reports/origins.json').write_text(json.dumps(data,indent=2))
