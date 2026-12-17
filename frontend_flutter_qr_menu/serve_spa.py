#!/usr/bin/env python3
"""Static file server for the QR menu Flutter web build.

The app uses path-based routing (usePathUrlStrategy() in main.dart), so a
table's QR code points at a URL like /table/<token> — a client-side route,
not a real file. A plain `python -m http.server` has nothing at that path
and 404s. This server falls back to index.html for any path that isn't a
real file on disk, same as any standard SPA/static host would, so those
routes load the app (which then reads the token from the URL itself)
instead of failing.

Usage: python3 serve_spa.py [port]   (default port: 5050)
"""
import functools
import http.server
import mimetypes
import os
import sys

PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 5050
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "build", "web")

# Python's mimetypes module doesn't always know these on every system —
# make sure the browser gets a type it'll actually execute/parse as, not a
# generic octet-stream.
mimetypes.add_type("application/wasm", ".wasm")
mimetypes.add_type("application/javascript", ".js")
mimetypes.add_type("application/manifest+json", ".webmanifest")


class SpaRequestHandler(http.server.SimpleHTTPRequestHandler):
    def translate_path(self, path):
        # Drop query string/fragment before resolving to a file — a table
        # link may carry ?source=qr or similar someday.
        clean_path = path.split("?", 1)[0].split("#", 1)[0]
        full_path = super().translate_path(clean_path)
        if os.path.isdir(full_path):
            full_path = os.path.join(full_path, "index.html")
        if not os.path.isfile(full_path):
            return super().translate_path("/index.html")
        return full_path

    def log_message(self, format, *args):
        sys.stderr.write("%s - %s\n" % (self.address_string(), format % args))


def main():
    if not os.path.isdir(ROOT):
        print(f"ERROR: build output not found at {ROOT}", file=sys.stderr)
        print("Run 'flutter build web --release --dart-define=API_BASE_URL=...' first.",
              file=sys.stderr)
        sys.exit(1)

    handler = functools.partial(SpaRequestHandler, directory=ROOT)
    with http.server.ThreadingHTTPServer(("0.0.0.0", PORT), handler) as httpd:
        print(f"Serving {ROOT}")
        print(f"  -> http://0.0.0.0:{PORT}/  (SPA fallback enabled: unknown paths serve index.html)")
        try:
            httpd.serve_forever()
        except KeyboardInterrupt:
            pass


if __name__ == "__main__":
    main()
