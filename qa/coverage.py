import os
import re
from pathlib import Path

action = Path('develop')
expected = {f'{p.relative_to(action)}:{n}'
            for p in (action / 'src').rglob('*.sh')
            for n, line in enumerate(p.read_text().splitlines(), 1)
            if re.search(r'(?:^\s*|&&\s+|\$\()(?:list_dir="\$stage"\s+)?add_list\s+', line)}
seen = set()
rows = []
for job in sorted(Path('results').iterdir()):
    if job.name.startswith('generic-'): continue
    if job.name.startswith('debian-'):
        seen.update(line.split('\t', 1)[0] for line in (job / 'develop/calls.tsv').read_text().splitlines())
        continue
    statuses = [(job / ref / 'status').read_text().strip() for ref in ('ppa', 'develop')]
    rows.append('| ' + ' | '.join([job.name, *statuses]) + ' |')
    seen.update(line.split('\t', 1)[0] for line in (job / 'develop/calls.tsv').read_text().splitlines())
print('Executed call sites:\n' + '\n'.join(sorted(seen)))
print('\n'.join(rows))
assert len(rows) == 45, len(rows)
assert expected and expected == seen, (expected - seen, seen - expected)
with open(os.environ['GITHUB_STEP_SUMMARY'], 'a') as out:
    print(f'Executed all {len(expected)} add_list call sites.\n', file=out)
    print('| Job | PPA commit | Bazel commit |\n| --- | --- | --- |', file=out)
    print('\n'.join(rows), file=out)
