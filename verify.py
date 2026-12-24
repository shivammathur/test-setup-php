"""Check exactly what the runner received, before the action can modify it."""
import hashlib
import json
import os
from pathlib import Path
import shutil

temp = Path(os.environ["RUNNER_TEMP"])
actions = temp.parent / "_actions" / os.environ["GITHUB_REPOSITORY"]
snapshots = json.loads(Path("snapshots.json").read_text())
for label, spec in snapshots.items():
    base = actions / spec["ref"]
    paths = sorted(p.relative_to(base).as_posix() for p in base.rglob("*") if p.is_file())
    entries = "".join(f"{p} {hashlib.sha256((base / p).read_bytes()).hexdigest()}\n" for p in paths)
    digest = hashlib.sha256(entries.encode()).hexdigest()
    print(f"RUNNER_ARCHIVE {label} {len(paths)} {digest}")
    if len(paths) != spec["files"] or digest != spec["digest"]:
        raise RuntimeError(f"Unexpected runner archive for {label} in {base}")
    if label == "testable" and os.environ["VARIANT"] == label and os.environ["RUNNER_OS"] == "Linux":
        shutil.copytree(base, temp / "archived-source")
