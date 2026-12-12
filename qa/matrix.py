import json

tests = []
for suffix in ("", "-arm"):
    for distribution, releases in (("ubuntu", ("22.04", "24.04", "26.04")), ("debian", ("12", "13"))):
        for version in releases:
            image = distribution + ":" + version
            for container in (True, False) if distribution == "ubuntu" else (True,):
                runner = ("ubuntu-24.04" if container else "ubuntu-" + version) + suffix
                platform = (image + suffix if container else runner)
                def case(kind, php, mode="fast"):
                    tests.append(dict(platform=platform, label=runner, image=image if container else "",
                                      kind=kind, php=php, mode=mode))
                for mode in ("stock", "fast"):
                    case("packages", "8.2", mode)
                if container:
                    if distribution == "debian" and suffix:
                        for mode in ("stock", "fast"):
                            case("builder-availability", "8.4", mode)
                    else:
                        case("builder", "8.4")
                    if distribution == "debian":
                        case("debugsym", "8.2")
                    if distribution == "ubuntu" and version == "24.04":
                        case("packages", "5.6")
                        case("packages", "7.4")
                else:
                    case("pre", "pre")
                    case("cache-debug", "8.4")
                    case("cache-zts", "8.4")
                    if suffix:
                        case("cache", "5.3")
                        case("cache", "8.7")
                    if version == "24.04":
                        case("builder-debug", "8.2")
                        case("builder-zts", "8.3")
                        case("builder-asan", "8.4")
                        case("builder-asan-zts", "8.4")
                        case("cache-debug-zts", "8.4")
                        case("cache-update-off", "8.2")
print(json.dumps(dict(include=tests),separators=(',', ':')))
