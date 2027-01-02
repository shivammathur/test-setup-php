import csv
import json
import os
from pathlib import Path
from statistics import mean, median

names = ['current','loader','bundled']
samples = [json.loads(p.read_text()) for p in Path('samples').glob('sample-*.json')]
samples.sort(key=lambda s:(s['trial'],names.index(s['variant'])))
fields = ['trial','variant','bytes','install_ms','shell_ms','before_ms','outside_shell_ms',
          'node','php','composer','image','arch','script_sha256','empty_post_ms']
with open('install.csv','w') as out:
    writer = csv.DictWriter(out, fieldnames=fields, extrasaction='ignore')
    writer.writeheader()
    writer.writerows(samples)
pairs = [s for s in samples if 'paired' in s]
with open('startup.csv','w') as out:
    writer = csv.writer(out)
    writer.writerow(['trial','round','order']+[v+'_ms' for v in names])
    for s in pairs:
        for i,run in enumerate(s['paired'],1):
            writer.writerow([s['trial'],i,','.join(run)]+[run[v] for v in names])

lines = [
    '## PHP 8.6 and Composer on Ubuntu 24.04, caching disabled',
    'Each install ran on a fresh runner. Times cover the Node 24 main process, including the PHP and Composer installer. Checkout and post-job work are excluded.',
    '',
    '| Bundle | Installs | Mean (ms) | Mean change (ms) | Median (ms) | Mean outside Bash (ms) |',
    '|---|---:|---:|---:|---:|---:|'
]
baseline = [s['install_ms'] for s in samples if s['variant']=='current']
for v in names:
    rows = [r for r in samples if r['variant']==v]
    if not rows or not baseline:
        continue
    times = [r['install_ms'] for r in rows]
    lines.append(f"| {v} | {len(times)} | {mean(times):.2f} | {mean(times)-mean(baseline):+.2f} | {median(times):.2f} | {mean(r['outside_shell_ms'] for r in rows):.2f} |")
if pairs:
    lines.extend(['','### Paired startup measurements',
        f'Each of {len(pairs)} runners launched each bundle in a new process six times using all six orders. Bash was replaced with a no-op for this comparison.',
        '', '| Bundle | Mean (ms) | Mean change (ms) |', '|---|---:|---:|'])
    for v in names:
        t = [mean(r[v] for r in s['paired']) for s in pairs]
        d = [mean(r[v]-r['current'] for r in s['paired']) for s in pairs]
        lines.append(f'| {v} | {mean(t):.2f} | {mean(d):+.2f} |')
    lines.extend(['',f"Launching an empty post script separately took {mean(s['empty_post_ms'] for s in pairs):.2f} ms on average."])
text = '\n'.join(lines)+'\n'
print(text)
Path('summary.md').write_text(text)
with open(os.environ['GITHUB_STEP_SUMMARY'],'a') as summary:
    summary.write(text)
assert len(samples)==150 and len(pairs)==50
assert {(r['trial'],r['variant']) for r in samples}=={(i,v) for i in range(1,51) for v in names}
assert len({s['script_sha256'] for s in samples})==1
