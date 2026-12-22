#!/usr/bin/env bash
set -euo pipefail

###############################################################################
# Isolated public TEST deployment for MenaLeabTest
#
# Touches ZERO existing VPS containers, volumes, networks, or ports (80/443/
# 8088/8090 remain untouched). Deploys brand-new containers under compose
# project "menaleab-test":
#   - menaleab-mysql      (internal 3306, volume menaleab_db_data)
#   - menaleab-backend    (internal 8081, volume menaleab_uploads, -Xmx768m)
#   - menaleab-admin-web   (host port 8092 -> 80)
#   - menaleab-pos-web     (host port 8093 -> 80)
#   - menaleab-qr-menu-web (host port 8096 -> 80)
###############################################################################

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MENALEAB_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

VPS_HOST="${VPS_HOST:-root@38.242.243.27}"
VPS_IP="${VPS_HOST#*@}"
REMOTE_DIR="${REMOTE_DIR:-/opt/menaleab-test}"
ADMIN_PORT="${ADMIN_PORT:-8092}"
POS_PORT="${POS_PORT:-8093}"
QR_MENU_PORT="${QR_MENU_PORT:-8096}"
SKIP_BUILD="${SKIP_BUILD:-0}"

# Locate Flutter SDK
if [[ -n "${FLUTTER_BIN:-}" ]]; then
  FLUTTER="$FLUTTER_BIN"
elif command -v flutter >/dev/null 2>&1; then
  FLUTTER="$(command -v flutter)"
elif [[ -x "$HOME/development/flutter/bin/flutter" ]]; then
  FLUTTER="$HOME/development/flutter/bin/flutter"
else
  echo "ERROR: flutter binary not found. Set FLUTTER_BIN=/path/to/flutter." >&2
  exit 1
fi

STAGE_DIR="$(mktemp -d)"
cleanup() {
  rm -rf "$STAGE_DIR"
}
trap cleanup EXIT

if [[ "$SKIP_BUILD" != "1" ]]; then
  echo "==> [1/5] Building Spring Boot backend image (menaleab-backend:test)..."
  MVN_BIN="${MVN_BIN:-}"
  if [[ -z "$MVN_BIN" ]]; then
    if command -v mvn >/dev/null 2>&1; then
      MVN_BIN="$(command -v mvn)"
    elif [[ -x "$HOME/.sdkman/candidates/maven/current/bin/mvn" ]]; then
      MVN_BIN="$HOME/.sdkman/candidates/maven/current/bin/mvn"
    fi
  fi
  if [[ -n "$MVN_BIN" ]]; then
    (
      cd "$MENALEAB_DIR/backend-spring-boot"
      if [[ -z "${JAVA_HOME:-}" && -d "$HOME/.jdks/openjdk-25.0.2" ]]; then
        export JAVA_HOME="$HOME/.jdks/openjdk-25.0.2"
      fi
      "$MVN_BIN" -B -DskipTests package
    )
    mkdir -p "$STAGE_DIR/backend"
    cp "$MENALEAB_DIR/backend-spring-boot/target/backend-1.0.0.jar" "$STAGE_DIR/backend/app.jar"
    cp "$SCRIPT_DIR/Dockerfile.backend" "$STAGE_DIR/backend/Dockerfile"
    docker build -t menaleab-backend:test "$STAGE_DIR/backend"
  else
    docker build -t menaleab-backend:test "$MENALEAB_DIR/backend-spring-boot"
  fi

  echo "==> [2/5] Building Admin Flutter Web (USE_SAME_ORIGIN=true)..."
  (
    cd "$MENALEAB_DIR/admin_panel_flutter_web"
    "$FLUTTER" pub get
    "$FLUTTER" build web --release --dart-define=USE_SAME_ORIGIN=true
  )
  mkdir -p "$STAGE_DIR/admin/web"
  cp -a "$MENALEAB_DIR/admin_panel_flutter_web/build/web/." "$STAGE_DIR/admin/web/"
  cp "$SCRIPT_DIR/nginx-web.conf" "$STAGE_DIR/admin/nginx-web.conf"
  cp "$SCRIPT_DIR/Dockerfile.web" "$STAGE_DIR/admin/Dockerfile"
  docker build -t menaleab-admin-web:test "$STAGE_DIR/admin"

  echo "==> [3/5] Building POS Flutter Web (USE_SAME_ORIGIN=true)..."
  (
    cd "$MENALEAB_DIR/frontend-flutter-pos"
    "$FLUTTER" pub get
    "$FLUTTER" build web --release --dart-define=USE_SAME_ORIGIN=true
  )
  mkdir -p "$STAGE_DIR/pos/web"
  cp -a "$MENALEAB_DIR/frontend-flutter-pos/build/web/." "$STAGE_DIR/pos/web/"
  cp "$SCRIPT_DIR/nginx-web.conf" "$STAGE_DIR/pos/nginx-web.conf"
  cp "$SCRIPT_DIR/Dockerfile.web" "$STAGE_DIR/pos/Dockerfile"
  docker build -t menaleab-pos-web:test "$STAGE_DIR/pos"
  echo "==> [4/6] Building QR Order Menu Flutter Web (USE_SAME_ORIGIN=true)..."
  (
    cd "$MENALEAB_DIR/frontend_flutter_qr_menu"
    "$FLUTTER" pub get
    "$FLUTTER" build web --release --dart-define=USE_SAME_ORIGIN=true
  )
  mkdir -p "$STAGE_DIR/qrmenu/web"
  cp -a "$MENALEAB_DIR/frontend_flutter_qr_menu/build/web/." "$STAGE_DIR/qrmenu/web/"
  cp "$SCRIPT_DIR/nginx-web.conf" "$STAGE_DIR/qrmenu/nginx-web.conf"
  cp "$SCRIPT_DIR/Dockerfile.web" "$STAGE_DIR/qrmenu/Dockerfile"
  docker build -t menaleab-qr-menu-web:test "$STAGE_DIR/qrmenu"
fi

echo "==> [5/6] Exporting images & uploading to $VPS_HOST:$REMOTE_DIR..."
TAR_PATH="$STAGE_DIR/menaleab-test-images.tar.gz"
docker save menaleab-backend:test menaleab-admin-web:test menaleab-pos-web:test menaleab-qr-menu-web:test | gzip -1 > "$TAR_PATH"

ssh "$VPS_HOST" "mkdir -p '$REMOTE_DIR'"
scp "$TAR_PATH" "$SCRIPT_DIR/docker-compose.test.yml" "$SCRIPT_DIR/.env.test.example" "$VPS_HOST:$REMOTE_DIR/"

echo "==> [6/6] Starting isolated menaleab-test stack on VPS (existing containers untouched)..."
ssh "$VPS_HOST" bash -s -- "$REMOTE_DIR" "$VPS_IP" "$ADMIN_PORT" "$POS_PORT" "$QR_MENU_PORT" <<'REMOTE_SCRIPT'
set -euo pipefail
REMOTE_DIR="$1"
VPS_IP="$2"
ADMIN_PORT="$3"
POS_PORT="$4"
QR_MENU_PORT="$5"

cd "$REMOTE_DIR"

# Refuse to proceed if target ports are already used by anything other than our own test containers
for p in "$ADMIN_PORT" "$POS_PORT" "$QR_MENU_PORT"; do
  if ss -tuln | grep -qE "[:.]$p\b"; then
    if ! docker ps --format '{{.Names}} {{.Ports}}' | grep -qE "menaleab-(admin|pos|qr-menu)-web.*:$p->"; then
      echo "ERROR: Port $p is already in use by another process/container. Aborting without changes." >&2
      exit 1
    fi
  fi
done

if [[ ! -f .env.test ]]; then
  DB_PW="$(openssl rand -hex 18)"
  ROOT_PW="$(openssl rand -hex 18)"
  JWT_SEC="$(openssl rand -base64 48 | tr -d '\n')"
  cat > .env.test <<EOF
DB_NAME=menaleab_pos
DB_USER=menaleab_user
DB_PASSWORD=${DB_PW}
DB_ROOT_PASSWORD=${ROOT_PW}
JWT_SECRET=${JWT_SEC}
CORS_ALLOWED_ORIGINS=https://admin-web-test.duckdns.org,https://organization-pos-test.duckdns.org,https://qr-order.duckdns.org,http://${VPS_IP}:${ADMIN_PORT},http://${VPS_IP}:${POS_PORT},http://${VPS_IP}:${QR_MENU_PORT}
JAVA_TOOL_OPTIONS="-Xms64m -Xmx320m -XX:MaxMetaspaceSize=160m -XX:+UseSerialGC -Xss256k"
EOF
  chmod 600 .env.test
  echo "Generated fresh $REMOTE_DIR/.env.test"
fi

echo "Loading Docker images..."
gunzip -c menaleab-test-images.tar.gz | docker load
rm -f menaleab-test-images.tar.gz

docker compose -p menaleab-test -f docker-compose.test.yml --env-file .env.test up -d

echo "Waiting for menaleab-backend health..."
for i in $(seq 1 40); do
  status="$(docker inspect -f '{{.State.Health.Status}}' menaleab-backend 2>/dev/null || echo starting)"
  if [[ "$status" == "healthy" ]]; then
    break
  fi
  sleep 3
done

# Harden seeded SUPER_ADMIN account that ships with public Password123! hash in V211
DB_NAME_VAL="$(grep -E '^DB_NAME=' .env.test | cut -d= -f2- | tr -d '"' || echo menaleab_pos)"
DB_ROOT_PW_VAL="$(grep -E '^DB_ROOT_PASSWORD=' .env.test | cut -d= -f2- | tr -d '"')"
docker exec -i menaleab-mysql mysql -u root -p"$DB_ROOT_PW_VAL" "$DB_NAME_VAL" <<'SQL'
UPDATE users
SET active = 0, token_version = token_version + 1
WHERE email = 'super.admin@kaknnea.local'
  AND password_hash = '$2a$10$wSr0RBFuDlX17/BqATEoseZLW.j74GsTVj7KV19HK.tyiPBCymlP.';
SQL

echo ""
echo "=== MenaLeabTest isolated stack is UP ==="
docker ps --filter "name=menaleab-" --format "table {{.Names}}\t{{.Status}}\t{{.Ports}}"
echo ""
echo "Admin Web URL     : http://${VPS_IP}:${ADMIN_PORT}"
echo "POS Web URL       : http://${VPS_IP}:${POS_PORT}"
echo "QR Order Menu URL : http://${VPS_IP}:${QR_MENU_PORT}"
echo "REMINDER      : Rotate passwords for seeded test accounts (owner@kaknnea.local, manager@kaknnea.local, cashier@kaknnea.local) if sharing publicly."
REMOTE_SCRIPT
