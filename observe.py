import os
from pathlib import Path
import shutil
import subprocess
import sys

requested, required, ps_target, ps_version = sys.argv[1:]
windows = os.name == 'nt'
home = Path(os.environ['APPDATA']) / 'Composer' if windows else Path.home() / '.composer'
name = 'phpstan.bat' if windows else 'phpstan'
scoped = home / 'vendor' / 'bin' / '_tools' / 'phpstan' / 'vendor' / 'bin' / name
def version(path):
    command = ['cmd', '/d', '/c', str(path), '--version'] if windows else [str(path), '--version']
    return subprocess.check_output(command, text=True).strip().split()[-1]
direct = version(scoped)
selected = Path(shutil.which(name))
actual = version(selected)
ps = ps_version.strip().split()[-1]
assert direct == requested, (scoped, direct, requested)
print(f'Installed {direct}; PATH selected {actual} at {selected}; PowerShell selected {ps} via {ps_target}.', flush=True)
if required == 'yes':
    assert (actual, ps) == (requested, requested)
