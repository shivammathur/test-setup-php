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
    assert int(count) in [asset['bytes'], *[a['bytes'] for a in asset['prefixes']]]
    if requested != 'full': assert requested == '0-' + str(int(count)-1)
    local = root/'ranges.tsv'
    reads = [line.split()[1] for line in local.read_text().splitlines() if line.split()[0] == sys.argv[2]] if local.exists() else []
    print('Local file ranges', reads)
    if int(count) > asset['prefixes'][0]['bytes'] and sys.argv[2] == 'cold':
        cuts = [p['bytes'] for p in asset['prefixes']] + [asset['bytes']]
        valid = {f'{x}-{y-1}' for x,y in zip(cuts,cuts[1:]) if y <= int(count)}
        assert reads and reads[0] == '1-1' and len(reads)>1, reads
        assert set(reads[1:]) <= valid, (valid, reads)
    if int(count) == asset['prefixes'][0]['bytes']:
        assert not reads, reads
    print('Verified download', count, 'of', asset['bytes'], 'bytes')
PY
