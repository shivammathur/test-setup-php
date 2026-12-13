#!/usr/bin/env bash
set -euo pipefail
bash .cache-tools/scripts/tests/e2e/setup-php.test.sh
cat "$RUNNER_TEMP/install-timings.txt" "$RUNNER_TEMP/requests.tsv"
python3 - "$RUNNER_TEMP" "$1" <<'PY'
import json, pathlib, platform, sys
root = pathlib.Path(sys.argv[1])
assets = json.loads((root/'verified/manifest.json').read_text())['assets']
asset, = [a for a in assets if a['architecture']==platform.machine() and a['thread_safety']=='nts' and a['build']=='release']
attempts = [line.split() for line in (root/'requests.tsv').read_text().splitlines() if line.split()[0] == sys.argv[2]]
if sys.argv[2] == 'warm' and not attempts:
    print('setup-php reused active PHP')
else:
    assert len(attempts) == 1, attempts
    _, requested, count, status = attempts[0]
    assert int(status) == 0
    assert int(count) in [asset['bytes'], *[a['bytes'] for a in asset.get('prefixes',[])]]
    if requested != 'full': assert requested == '0-' + str(int(count)-1)
    print('Verified download', count, 'of', asset['bytes'], 'bytes')
PY
