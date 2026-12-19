from pathlib import Path
import os, json
from profile_install import read_profile

data = {k: os.environ[k] for k in ['PHP_VERSION', 'IMAGE', 'VARIANT', 'BUILD', 'THREADS', 'TRIAL']}
for path in Path('reports').glob('*.ok'):
    data[path.stem] = read_profile(path.with_suffix(''))
Path('reports/results.json').write_text(json.dumps(data, indent=2))
print('TIMES', json.dumps(data))
with open(os.environ['GITHUB_STEP_SUMMARY'], 'a') as f:
    print('### Installer times in milliseconds\n\n|Trial|Download|Extract|After extraction|Total|\n|---|---:|---:|---:|---:|', file=f)
    for k,v in sorted(data.items()):
        if isinstance(v, dict):
            print(f'|{k}|'+ '|'.join(str(round(v[m]*1000,1)) for m in ['transfer','extract','after_extraction','total'])+'|',file=f)
