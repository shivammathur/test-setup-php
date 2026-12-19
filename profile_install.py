"""Read the trace of a php-ubuntu install and count overlapping work only once."""
from pathlib import Path
import sys,re

def read_profile(prefix):
    text=Path(str(prefix)+'.trace').read_text()
    start,finish=map(float,Path(str(prefix)+'.time').read_text().split())
    commands=[(float(t),fn,c) for t,fn,c in re.findall(r'^\++(\d+\.\d+) ([^: ]+):\d+: (.+)$',text,re.M)]
    def at(cmd,fn=None,default=None):
        return next((t for t,f,c in commands if c.startswith(cmd) and (not fn or f==fn)),default)
    transfer=at('sudo curl ',default=at('sudo cp /var/lib/dpkg/status '))
    copied=at('sudo cp /var/lib/dpkg/status ')
    extraction=at('sudo tar ')
    after=at('merge_pid=',default=at('sudo LC_ALL='))
    alternatives=at('fix_alternatives','main',after)
    fpm=at('service_pid=',default=at('fix_service','main'))
    complete=at('fix_redis_linking','main',finish)
    # Group the service and apt when running concurrently.
    points=[start, transfer, copied, extraction, after, alternatives, fpm, complete, finish]
    parts=['startup','download_or_decode','prepare_files','extract','before_links','links','fpm_and_apt','redis']
    metrics={part:round(b-a,6) for part,a,b in zip(parts,points,points[1:])}
    metrics['total']=round(finish-start,6)
    metrics['payload_to_disk']=round(after-transfer,6)
    metrics['after_extract']=round(finish-after,6)
    metrics['service_reload']='sudo systemctl daemon-reload' in text
    metrics['apt_update']='sudo apt-get update' in text
    metrics['apt_repair']='sudo apt --fix-broken' in text
    metrics['attempts']=text.count('sudo curl ')
    return metrics
if __name__=='__main__':
    for key,value in read_profile(sys.argv[1]).items():
        print(f'{key:22s} {value*1000:8.2f} ms' if type(value) is float else f'{key:22s} {value}')
