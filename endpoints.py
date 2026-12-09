import concurrent.futures
import hashlib
import json
import subprocess
from pathlib import Path


def probe(host):
    filename = Path(host + '.tar.gz')
    url = f'https://{host}/ibmdl/export/pub/software/data/db2/drivers/odbc_cli/linuxx64_odbc_cli.tar.gz'
    proc = subprocess.run(['curl', '-sSL', '--connect-timeout', '10', '--max-time', '45', '--retry', '2', '-o', str(filename), '-w', '%{json}', url], capture_output=True, text=True, timeout=150)
    result = {'host': host, 'exit': proc.returncode, 'stderr': proc.stderr, 'transport': json.loads(proc.stdout)}
    if proc.returncode == 0 and result['transport']['http_code'] == 200:
        result['sha256'] = hashlib.sha256(filename.read_bytes()).hexdigest()
        assert result['sha256'] == '77b754d19be2cd5c55f6feb8bd951c2b17aa6646289944855612c5a2ac555f55'
    filename.unlink(missing_ok=True)
    return result


with concurrent.futures.ThreadPoolExecutor(max_workers=3) as pool:
    results = list(pool.map(probe, ['public.dhe.ibm.com', 'download.boulder.ibm.com', 'www3.software.ibm.com']))
Path('endpoints.json').write_text(json.dumps(results, indent=2))
print(json.dumps(results, indent=2))
assert all(result['exit'] == 0 and result['transport']['http_code'] == 200 for result in results), 'An IBM endpoint failed; see transport evidence'
