import json
from pathlib import Path
import shutil
import subprocess
import sys

expected, updates, shell_output = sys.argv[1:]
launcher = Path(shutil.which("phpstan")).resolve()
project = launcher.parents[2]
assert project.name == "phpstan" and project.parent.name == "_tools", launcher
locked = json.loads((project / "composer.lock").read_text(encoding="utf-8-sig"))
version = next(p["version"] for p in locked["packages"] if p["name"] == "phpstan/phpstan")
assert version == expected or (expected.endswith(".*") and version.startswith(expected[:-1])), version
out = subprocess.check_output("phpstan --version", shell=True, text=True).strip()
assert out.endswith(" " + version) and shell_output.endswith(" " + version), (out, shell_output)
counter = project / "updates.txt"
actual = len(counter.read_text().splitlines()) if counter.exists() else 0
assert actual == int(updates), (actual, updates)
print(f"{launcher} ran {version}. Composer update calls since the first install: {actual}.")
manifest = project / "composer.json"
data = json.loads(manifest.read_text(encoding="utf-8-sig"))
if "pre-update-cmd" not in data.get("scripts", {}):
    data.setdefault("scripts", {})["pre-update-cmd"] = """@php -r "file_put_contents('updates.txt', 'update'.PHP_EOL, FILE_APPEND);" """
    manifest.write_text(json.dumps(data), encoding="utf-8")
