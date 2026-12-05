import os
import subprocess
import sys
import threading
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path

root = Path(sys.argv[1]).resolve()
def manifest(*releases):
    rows = [f'<r><v>{version}</v><s>{state}</s></r>' for version, state in releases]
    return '\n'.join(['<a xmlns="http://pear.php.net/dtd/rest.allreleases">', *rows, '</a>']).encode()

prereleases = manifest(('3.2.0beta1', 'beta'), ('2.2.0', 'alpha'))
mixed = manifest(('3.2.0beta1', 'beta'), ('2.1.0', 'stable'))
cases = [
    ('mixed', 200, mixed, False, 'stable', '', '2.1.0'),
    ('prereleases only', 200, prereleases, False, 'stable', '', '3.2.0beta1'),
    ('default stability', 200, prereleases, False, '', '', '3.2.0beta1'),
    ('matching major', 200, prereleases, False, 'stable', '2', '2.2.0'),
    ('stable exists in another major', 200, mixed, False, 'stable', '3', ''),
    ('explicit beta', 200, mixed, False, 'beta', '', '3.2.0beta1'),
    ('exact pin', 200, prereleases, False, '3.2.0BETA1', '', '3.2.0beta1'),
    ('unavailable pinned metadata', 503, prereleases, False, '3.2.0BETA1', '', '3.2.0BETA1'),
    ('no releases', 200, manifest(), False, 'stable', '', ''),
    ('HTTP error with release data', 503, prereleases, False, 'stable', '', ''),
    ('failed transfer with release data', 200, prereleases, True, 'stable', '', ''),
    ('incomplete list', 200, prereleases[:-4], False, 'stable', '', ''),
    ('non-XML response', 200, b'Service unavailable', False, 'stable', '', ''),
]
class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        self.server.calls += 1
        status, body, truncate = self.server.fixture
        self.send_response(status)
        self.send_header('Content-Length', str(len(body) + (123 if truncate else 0)))
        self.end_headers()
        self.wfile.write(body)
    def log_message(self, *args):
        pass

shell = r'''
. "$1/src/scripts/unix.sh"
. "$1/src/scripts/extensions/add_extensions.sh"
sudo() {
  local args=("$@")
  args[${#args[@]}-1]="$FIXTURE_URL"
  command "${args[@]}"
}
get_pecl_version fixture "$2" "$3"
'''
with HTTPServer(('127.0.0.1', 0), Handler) as server:
    threading.Thread(target=server.serve_forever, daemon=True).start()
    env = dict(os.environ, FIXTURE_URL=f'http://127.0.0.1:{server.server_port}/allreleases.xml')
    for name, status, body, truncate, requested, major, expected in cases:
        server.calls = 0
        server.fixture = (status, body, truncate)
        value = subprocess.check_output(['bash', '-c', shell, 'check', str(root), requested, major], env=env, text=True).strip()
        assert (value, server.calls) == (expected, 1), (name, value, server.calls)
        print(f'{name}: {value or "(no version)"}; one request')
    server.shutdown()
