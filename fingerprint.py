import hashlib
import json
import os
from pathlib import Path
import platform
import re
import subprocess
import sys

def run(*args):
    return subprocess.check_output(args, text=True).strip()

def php(expression):
    return run("php", "-n", "-r", "echo " + expression + ";")

binary = Path(php("PHP_BINARY")).resolve()
patch = php("PHP_VERSION")
assert patch.startswith("8.4."), patch
state = Path(os.environ["RUNNER_TEMP"]) / "php-fingerprint.json"

def fingerprint():
    return [patch, str(binary), binary.stat().st_mtime_ns, hashlib.sha256(binary.read_bytes()).hexdigest()]

mode, *args = sys.argv[1:]
if mode == "mark":
    # Package archives preserve their own timestamps. Stamp the live executable to detect reinstalls.
    if os.name == "nt":
        os.utime(binary, (1000000000, 1000000000))
    else:
        subprocess.run(["sudo", "touch", "-t", "200109090146.40", str(binary)], check=True)
    state.write_text(json.dumps(fingerprint()))
elif mode == "check":
    before, after = json.loads(state.read_text()), fingerprint()
    assert before == after, (before, after)
    assert patch == args[0], (patch, args)
elif mode == "update":
    assert patch == args[0], (patch, args)
    old = json.loads(state.read_text())[0]
    assert tuple(map(int, patch.split("."))) >= tuple(map(int, old.split("."))), (old, patch)
    print(f"Default update {old} -> {patch}")
elif mode == "variant":
    variant = args[0]
    if "zts" in variant:
        assert php("PHP_ZTS") == "1"
    if variant == "asan":
        assert re.search(r"\b__asan_init\b", run("readelf", "-Ws", str(binary)))
    if "debug" in variant:
        if platform.system() == "Linux":
            build = re.search(r"Build ID: (\w+)", run("readelf", "-n", str(binary)))[1]
            assert Path(f"/usr/lib/debug/.build-id/{build[:2]}/{build[2:]}.debug").is_file() or ".debug_info" in run("readelf", "-WS", str(binary))
        elif platform.system() == "Darwin":
            assert php("PHP_DEBUG") == "1"
        else:
            assert any(binary.parent.glob("php*.pdb"))
