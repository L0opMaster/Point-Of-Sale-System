import http.server
import os
import sys

WEB_ROOT = sys.argv[1] if len(sys.argv) > 1 else "."
HOST = sys.argv[2] if len(sys.argv) > 2 else "0.0.0.0"
PORT = int(sys.argv[3]) if len(sys.argv) > 3 else 5050


class SpaHandler(http.server.SimpleHTTPRequestHandler):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory=WEB_ROOT, **kwargs)

    def do_GET(self):
        path = self.translate_path(self.path.split("?", 1)[0])
        # Flutter web SPA: any route with no file extension and no matching
        # file on disk (e.g. /table/abc123) is client-side routing — serve
        # index.html so go_router can pick it up, instead of 404ing.
        if not os.path.exists(path) and "." not in os.path.basename(path):
            self.path = "/index.html"
        return super().do_GET()

    def log_message(self, format, *args):
        pass  # keep this quiet; it's a background process


if __name__ == "__main__":
    server = http.server.ThreadingHTTPServer((HOST, PORT), SpaHandler)
    print(f"Serving {WEB_ROOT} on http://{HOST}:{PORT}")
    server.serve_forever()
