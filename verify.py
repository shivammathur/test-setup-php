import concurrent.futures
import hashlib
import json
from pathlib import Path
import subprocess
import sys
import tarfile
from urllib.parse import quote

series = sys.argv[1]
base = f'https://github.com/shivammathur/php-builder/releases/download/{series}/'
expected = json.loads(Path("expected.json").read_text())
assets = expected[series]
curl = ['curl', '-fsSL', '--retry', '3', '--retry-all-errors', '--max-time', '75']
installer = subprocess.check_output(curl+[base+'install.sh'])
assert hashlib.sha256(installer).hexdigest() == expected['installer']
subprocess.run(['bash', '-n'], input=installer, check=True)

def verify(name):
    size, content = assets[name]
    frame = subprocess.check_output(curl + ['--range',f'0-{size-1}', '--max-filesize','512', base+quote(name)])
    assert len(frame) == size, name
    raw = subprocess.check_output(['zstd','-qdc'], input=frame)
    info = tarfile.TarInfo.frombuf(raw[:512], 'utf-8', 'strict')
    assert info.isfile() and info.name == f'./etc/php/{series}/.php-builder-manifest', name
    assert info.mode == 0o644 and info.uid == info.gid == 0
    assert raw[512:512+info.size].decode() == content+'\n', name
    print(name, content, flush=True)

with concurrent.futures.ThreadPoolExecutor(3) as pool:
    list(pool.map(verify, assets))
print(f"Verified {len(assets)} public manifests and install.sh for PHP {series}.")
