import shutil
import subprocess
import sys

for name in ("upsun", "upsun-cli"):
    path = shutil.which(name)
    assert path, name
    actual = subprocess.check_output([path, "--version"], text=True).strip()
    print(path, actual)
    assert actual.split()[-1] == sys.argv[1], (actual, sys.argv[1])
