import json, os
from pathlib import Path
expected = {(r['extension'], r['ts']) for r in json.loads(Path('checks/expected.json').read_text())}
results = [json.loads(p.read_text()) for p in Path('artifacts').rglob('result.json')]
actual = {(r['extension'], r['ts']) for r in results}
failed = [r for r in results if r['status'] != 'pass']
report = {'expected': len(expected), 'passed': len(results) - len(failed), 'failed': len(failed), 'missing': sorted(expected-actual), 'results': sorted(results,key=lambda r:(r['extension'],r['ts']))}
Path('summary.json').write_text(json.dumps(report,indent=2)+'\n')
lines = [f"Published extension smoke: {report['passed']}/{len(expected)} passed", '', 'All cases install through setup-php from the public release service and require the exact validated DLL SHA256.', '', '| Extension | Thread safety | Version | Status |', '|---|---|---|---|']
for r in report['results']:
    lines.append(f"| {r['extension']} | {r['ts']} | {r.get('runtime',{}).get('version','')} | {r['status']} |")
summary = '\n'.join(lines)+'\n'
Path('summary.md').write_text(summary)
with open(os.environ['GITHUB_STEP_SUMMARY'],'a') as f: f.write(summary)
print(summary)
if failed or actual != expected or len(results) != len(expected): raise SystemExit(1)
