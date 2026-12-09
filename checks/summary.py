import json, os
from pathlib import Path
manifest = json.loads(Path('checks/manifest.json').read_text())
expected = {(e,t) for e in manifest['extensions'] for t in ['nts','ts']} - {('parallel','nts'),('wincache','ts')}
fresh = [json.loads(p.read_text()) for p in Path('artifacts').rglob('result.json')]
by_key = {}
baseline = Path('baseline/summary.json')
if baseline.exists():
    by_key.update({(r['extension'], r['ts']): r for r in json.loads(baseline.read_text())['results']})
by_key.update({(r['extension'], r['ts']): r for r in fresh})
results = list(by_key.values())
required_recheck = {(r['extension'],r['ts']) for r in manifest.get('recheck',[])} if os.getenv('REQUIRE_RECHECK') == 'true' else set()
missing_recheck = required_recheck - {(r['extension'],r['ts']) for r in fresh}
actual = {(r['extension'],r['ts']) for r in results}
missing = expected - actual
failures = [r for r in results if r['status'] != 'pass']
candidate_cases = [r for r in results if r.get('candidate')]
metadata_refresh_cases = [r for r in results if r.get('metadata_refresh')]
report = {'candidate_cases': len(candidate_cases), 'metadata_refresh_cases': len(metadata_refresh_cases), 'issue': manifest['issue'], 'setup_php_ref': manifest['setup_php_ref'], 'expected': len(expected), 'passed': len(results)-len(failures), 'failed': len(failures), 'missing': sorted(missing), 'missing_recheck': sorted(missing_recheck), 'fresh_results': len(fresh), 'baseline_run': manifest.get('baseline_run') if baseline.exists() else None, 'unsupported': [{'extension':'parallel','ts':'nts','reason':'parallel requires ZTS'}, {'extension':'wincache','ts':'ts','reason':'Only NTS was built'}], 'results': sorted(results,key=lambda r:(r['extension'],r['ts']))}
Path('summary.json').write_text(json.dumps(report,indent=2)+'\n')
lines = [f"PHP 8.6 PECL smoke: {report['passed']}/{len(expected)} passed", '', f"Source: {manifest['issue']}", f"setup-php: `{manifest['setup_php_ref']}`", '', f"Candidate artifact cases: {len(candidate_cases)}; PECL metadata refresh cases: {len(metadata_refresh_cases)}.", 'Candidate artifacts are not yet published. Protobuf metadata refresh is a validation workaround; the original CDN index remains intermittent.', '', '| Extension | NTS | TS |', '|---|---|---|']
by_key = {(r['extension'],r['ts']):r for r in results}
for e in manifest['extensions']:
    cells = []
    for t in ['nts','ts']:
        r = by_key.get((e,t))
        cells.append((r['status'] + ' ' + str(r.get('runtime',{}).get('version',''))) if r else ('unsupported' if (e,t) not in expected else 'MISSING'))
    lines.append(f'| {e} | {cells[0]} | {cells[1]} |')
Path('summary.md').write_text('\n'.join(lines)+'\n')
with open(os.environ['GITHUB_STEP_SUMMARY'],'a') as f: f.write('\n'.join(lines)+'\n')
print('\n'.join(lines))
if missing or missing_recheck or failures or actual != expected: raise SystemExit(1)
