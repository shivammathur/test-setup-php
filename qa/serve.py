from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import os

class Archive(SimpleHTTPRequestHandler):
    def do_GET(self):
        with open("../requests", "a") as log:
            print(self.path, file=log)
        if any(part in self.path for part in ("/ondrej/php/ubuntu", "/ondrej/apache2/ubuntu", "/keys/ondrej/")):
            with open("../retired-requests", "a") as log:
                print(self.path, file=log)
            self.send_error(410)
            return
        if "If-Modified-Since" in self.headers:
            del self.headers["If-Modified-Since"]
        mode = Path("../route").read_text().strip()
        primary = self.path.startswith("/primary/")
        if (primary and mode in ("offline", "mirror-skew")) or (mode == "all-offline" and "/dists/" in self.path):
            self.send_error(503)
        elif ("/binary-" in self.path and mode == "both-bad") or (
            "/binary-" in self.path and "/Packages" in self.path and (mode == "mirror-skew" or (primary and mode == "bad-index"))
        ):
            body = b"out of sync"
            self.send_response(200)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
        else:
            if mode == "auth-then-offline" and self.path.startswith("/mirror/keys/"):
                Path("../route").write_text("all-offline")
            super().do_GET()
os.chdir(os.environ["ARCHIVE_ROOT"])
ThreadingHTTPServer(("127.0.0.1", 18763), Archive).serve_forever()
