import json

platforms = []
for version in ("22.04", "24.04", "26.04"):
    for arch, suffix in (("amd64", ""), ("arm64", "-arm")):
        label = f"ubuntu-{version}{suffix}"
        platforms.append((label, label, "", "ubuntu", version, arch))
for label in ("ubuntu-latest", "ubuntu-slim"):
    platforms.append((label, label, "", "ubuntu", "", "amd64"))
for distro, versions in (("ubuntu", ("22.04", "24.04", "26.04")), ("debian", ("12", "13"))):
    for version in versions:
        for arch, suffix in (("amd64", ""), ("arm64", "-arm")):
            name = f"self-{distro}-{version}-{arch}"
            platforms.append((name, f"ubuntu-24.04{suffix}", f"{distro}:{version}", distro, version, arch))

refs = {"main": "e8d43d139fbfbe401c32ef3a3a32e14075f20122", "develop": "609df6e6db557c230107d6514821f602ccb75707"}
rows = []
for name, label, image, distro, version, arch in platforms:
    for revision, sha in refs.items():
        rows.append(dict(name=name, label=label, image=image, distro=distro, version=version, arch=arch, revision=revision, sha=sha))
if __name__ == "__main__":
    print(json.dumps({"include": rows}, separators=(",", ":")))
