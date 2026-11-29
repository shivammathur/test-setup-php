import sys
from pathlib import Path

PRIMARY = "https://packages.sury.org/php/apt.gpg"
MIRROR = "https://ppa.setup-php.com/keys/sury/php.gpg"


def verify_trace(route, path):
    rows = [line.split("\t") for line in path.read_text().splitlines()]
    assert all(len(row) == 3 for row in rows), rows
    if route == "primary":
        expected = [PRIMARY]
    else:
        assert route in ("fallback", "keys-down")
        expected = [PRIMARY, MIRROR]
    assert [row[0] for row in rows] == expected, (expected, rows)
    for row in rows if route == "keys-down" else rows[:-1]:
        _, rc, http = row
        assert len(http) == 3 and http.isdigit(), row
        assert int(rc) != 0 or http != "200", row
    if route != "keys-down":
        assert rows[-1][1:] == ["0", "200"], rows[-1]


if __name__ == "__main__":
    verify_trace(sys.argv[1], Path(sys.argv[2]))
