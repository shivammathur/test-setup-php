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
    data = tool.read_bytes()
    digest = hashlib.sha256(data).hexdigest()
    assert digest == os.environ["PHPSTAN_SHA256"], (tool, digest)
    with Path(os.environ["GITHUB_ENV"]).open("a", encoding="utf-8") as env:
        print("PHPSTAN_SHA512=" + hashlib.sha512(data).hexdigest(), file=env)
    print("Verified release PHAR", tool, digest)
