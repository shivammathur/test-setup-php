import os
from pathlib import Path
import shutil
import subprocess
import sys

version, source, ps_output = sys.argv[1:]
windows = os.name == "nt"
home = Path(os.environ["APPDATA"]) / "Composer" if windows else Path.home() / ".composer"
scope = home / "vendor" / "bin" / "_tools" / "phpstan"
binary = "phpstan.bat" if windows else "phpstan"
expected_dir = scope / "phar" if source == "phar" else scope / "vendor" / "bin"
visible = Path(shutil.which(binary)).resolve()
expected = (expected_dir / binary).resolve()
assert visible == expected, (visible, expected)
out = subprocess.check_output("phpstan --version", shell=True, text=True).strip()
assert out.endswith(" " + version) and ps_output.strip().endswith(" " + version), (out, ps_output)
print(f"{source}: {visible} executed PHPStan {version} in both shells.")
