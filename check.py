import hashlib
import json
import os
from pathlib import Path
import sys

home = Path(os.environ["APPDATA"], "Composer") if os.name == "nt" else Path.home() / ".composer"
scoped = home / "vendor/bin/_tools/phpstan"
if sys.argv[1] == "composer":
    packages = json.loads((scoped / "composer.lock").read_text())["packages"]
    pkg = next(p for p in packages if p["name"] == "phpstan/phpstan")
    assert pkg["version"] == "2.1.30", pkg["version"]
    print("Scoped Composer package", pkg["version"])
else:
    tool = Path(r"C:\tools\php\phpstan") if os.name == "nt" else Path("/usr/local/bin/phpstan")
    digest = hashlib.sha256(tool.read_bytes()).hexdigest()
    assert digest == os.environ["PHPSTAN_SHA256"], (tool, digest)
    print("Verified release PHAR", tool, digest)
