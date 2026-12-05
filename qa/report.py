import csv
import os
from collections import Counter, defaultdict
from pathlib import Path

from matrix import rows

outcomes = defaultdict(dict)
missing = []
for row in rows:
    name, revision = row["name"], row["revision"]
    result = Path("artifacts", f"{name}--{revision}", "results")
    expected = {"apache2", "php", "blackfire", "shared-deb", "shared-deb822", "runtime"}
    expected.update(("bazel", "kitware"))
    if revision == "develop":
        expected.update(("lookup", "direct-mirror", "generic", "rotate-apache2-primary", "rotate-apache2-mirror"))
        if row["distro"] == "debian":
            expected.update(("debian-release-debug", "debian-rotate"))
        else:
            expected.update(("selection", "recovery", "launchpad-keys", "rotate-php-primary", "rotate-php-mirror"))
    checks = {}
    report = result / "checks.tsv"
    if report.is_file():
        assert (result / "revision").read_text().strip() == row["sha"]
        with report.open() as f:
            for case, status in csv.reader(f, delimiter="\t"):
                assert case not in checks, (name, revision, case)
                checks[case] = int(status)
    for case in expected:
        if case not in checks:
            missing.append((name, revision, case))
        outcomes[name, case][revision] = checks.get(case)

tallies = defaultdict(Counter)
details = []
for (name, case), record in sorted(outcomes.items()):
    category = "pass"
    if None in record.values():
        category = "missing"
    elif record["develop"]:
        if "main" not in record:
            category = "develop fixture failed"
        elif record["main"]:
            category = "both failed"
        else:
            category = "new failure"
    elif record.get("main"):
        category = "improved"
    tallies[case][category] += 1
    if category != "pass":
        details.append((name, case, category))

categories = ("pass", "improved", "new failure", "both failed", "develop fixture failed", "missing")
lines = ["| Check | " + " | ".join(categories) + " |", "|---|" + "---:|" * len(categories)]
for case, counts in sorted(tallies.items()):
    lines.append("| " + case + " | " + " | ".join(str(counts[key]) for key in categories) + " |")
if details:
    lines += ["", "| Environment | Check | Result |", "|---|---|---|"]
    lines += [f"| {name} | {case} | {category} |" for name, case, category in details]
report = "\n".join(lines) + "\n"
Path(os.environ["GITHUB_STEP_SUMMARY"]).write_text(report)
print(report)
raise SystemExit(any(counts[key] for counts in tallies.values() for key in ("missing", "new failure", "develop fixture failed")))
