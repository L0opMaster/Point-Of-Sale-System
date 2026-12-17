#!/usr/bin/env python3
"""Insert the /qr-menu/ nginx location block for the QR Menu customer app.

Backs up the config, then adds a `location /qr-menu/` block (serving the
Flutter web build from /var/www/meanleap/qr-menu with SPA fallback) before
the existing `# Backend API` block, if not already present.
"""
import shutil
import sys
import time

CONF = "/etc/nginx/sites-available/meanleap.kaknnea.com.conf"
MARKER = "  # Backend API\n  location /api/ {"
BLOCK = (
    "  # QR Menu customer app (Flutter web) - served from /var/www/meanleap/qr-menu\n"
    "  location /qr-menu/ {\n"
    "    alias /var/www/meanleap/qr-menu/;\n"
    "    try_files $uri $uri/ /qr-menu/index.html;\n"
    "  }\n"
    "\n"
    "  # Backend API\n"
    "  location /api/ {"
)

with open(CONF, "r", encoding="utf-8") as f:
    content = f.read()

if "location /qr-menu/" in content:
    print("ALREADY_PRESENT")
    sys.exit(0)

if MARKER not in content:
    print("ERROR_MARKER_NOT_FOUND")
    sys.exit(1)

# Backup
stamp = time.strftime("%Y%m%d%H%M%S")
shutil.copy2(CONF, f"{CONF}.bak-qrmenu-{stamp}")
print(f"BACKED_UP {CONF}.bak-qrmenu-{stamp}")

content = content.replace(MARKER, BLOCK, 1)
with open(CONF, "w", encoding="utf-8") as f:
    f.write(content)

print("INSERTED_OK")
