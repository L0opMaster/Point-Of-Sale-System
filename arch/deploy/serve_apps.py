#!/usr/bin/env python3
"""Serves any number of Flutter web builds locally, one port each, from a
single process — for macOS and Ubuntu/Linux (works on Windows too if
Python is installed there; otherwise use serve_apps.ps1, which needs no
install at all on Windows).

Reads apps.json (same folder as this script) for the list of apps:
  [{"name": "...", "port": 1234, "path": "relative/or/absolute/path"}, ...]

Add or remove apps by editing that file — no code changes needed. Each
app gets its own ThreadingHTTPServer on its own port, all running inside
this one process, with the same SPA fallback every Flutter web app needs
for client-side routing to work (serves index.html for any path that
isn't a real file on disk, e.g. /table/<token>).

Usage: python3 serve_apps.py [path/to/apps.json]
"""
import functools
import http.server
import json
import mimetypes
import os
import sys
import threading

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
CONFIG_PATH = sys.argv[1] if len(sys.argv) > 1 else os.path.join(SCRIPT_DIR, "apps.json")

mimetypes.add_type("application/wasm", ".wasm")
mimetypes.add_type("application/javascript", ".js")
mimetypes.add_type("application/manifest+json", ".webmanifest")


class SpaRequestHandler(http.server.SimpleHTTPRequestHandler):
    def translate_path(self, path):
        clean_path = path.split("?", 1)[0].split("#", 1)[0]
        full_path = super().translate_path(clean_path)
        if os.path.isdir(full_path):
            full_path = os.path.join(full_path, "index.html")
        if not os.path.isfile(full_path):
            return super().translate_path("/index.html")
        return full_path

    def log_message(self, format, *args):
        sys.stderr.write("[%s] %s - %s\n" % (self.server.app_name, self.address_string(), format % args))


def serve_one(name, port, path):
    root = os.path.abspath(os.path.join(SCRIPT_DIR, path))
    if not os.path.isdir(root):
        print(f"[{name}] SKIPPED — build output not found at {root}", file=sys.stderr, flush=True)
        print(f"[{name}] Run 'flutter build web --release --dart-define=API_BASE_URL=...' for it first.",
              file=sys.stderr, flush=True)
        return
    handler = functools.partial(SpaRequestHandler, directory=root)
    httpd = http.server.ThreadingHTTPServer(("0.0.0.0", port), handler)
    httpd.app_name = name
    print(f"[{name}] serving {root}", flush=True)
    print(f"[{name}]   -> http://0.0.0.0:{port}/", flush=True)
    httpd.serve_forever()


def main():
    if not os.path.isfile(CONFIG_PATH):
        print(f"ERROR: config not found at {CONFIG_PATH}", file=sys.stderr)
        sys.exit(1)
    with open(CONFIG_PATH) as f:
        apps = json.load(f)
    if not apps:
        print("No apps listed in apps.json — nothing to serve.", file=sys.stderr)
        sys.exit(1)

    threads = []
    for app in apps:
        t = threading.Thread(
            target=serve_one, args=(app["name"], app["port"], app["path"]), daemon=True
        )
        t.start()
        threads.append(t)

    print(f"\n{len(apps)} app(s) configured. Press Ctrl+C to stop all of them.\n", flush=True)
    try:
        for t in threads:
            t.join()
    except KeyboardInterrupt:
        print("\nStopping.")


if __name__ == "__main__":
    main()
