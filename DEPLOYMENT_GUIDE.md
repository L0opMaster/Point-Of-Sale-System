# KAKNNEA POS (`MenaLeabTest`) — Deployment Guide & Interview Walkthrough

This document explains how this system is deployed — starting from the **general architecture** (how to explain it clearly in an interview) down to the **exact real-world deployment flow** we executed on the shared VPS without disturbing existing client containers.

---

## 1. General Overview (30-Second Interview Summary)

> *"Our platform is a 3-tier containerized monorepo: a **Spring Boot 3.5 (Java 25)** REST + WebSocket API backed by **MySQL 8.0** with **Flyway** schema migrations, and two **Flutter Web** SPAs (Admin Panel and POS Terminal) served by **Nginx**. Each frontend container uses Nginx both to serve static web assets with SPA fallback routing and to reverse-proxy `/api/`, `/media/`, and `/ws/` traffic to the backend over an isolated Docker bridge network. On a shared VPS that already hosts live client containers, we isolate every new test stack by Compose project name, container names, Docker network, named volumes, and unused host ports — and we run a read-only audit and health verification before and after every deploy."*

### Architecture at a Glance

```text
Browser (Admin Web :8092) ──▶ menaleab-admin-web (Nginx) ──┐
                                                           ├──▶ menaleab-backend:8081 (Spring Boot) ──▶ menaleab-mysql:3306
Browser (POS Web   :8093) ──▶ menaleab-pos-web   (Nginx) ──┘          │
                                                                      └── /app/uploads (menaleab_uploads volume)

Existing Live VPS Containers (100% Untouched):
  • kaknnea-admin (:80 / :443) ──▶ kaknnea-backend:8081 ──▶ kaknnea-mysql
  • kaknnea-admin-uat (127.0.0.1:8088) ──▶ kaknnea-backend-uat ──▶ kaknnea-mysql-uat
  • kaknnea-qrmenu-backend (:8090)
  • kaknnea-uptime-kuma (:3001)
```

---

## 2. General Principles Before Deploying Any Full-Stack App

When interviewers ask *"What do you check before deploying to a server?"*, break it into four areas:

1. **Environment & Secrets Separation**
   - Never hardcode production DB passwords, JWT signing keys, or `localhost` URLs in source code.
   - Generate secrets (`JWT_SECRET`, DB passwords) on the server in a `chmod 600` `.env` file outside Git.
   - Disable or rotate any default/seeded accounts created by early database migrations.

2. **Reverse Proxy, CORS, and WebSocket Compatibility**
   - **Same-Origin Proxying:** Serving the SPA and proxying `/api/` + `/ws/` through the same Nginx host/port avoids browser CORS issues and hardcoded backend IPs.
   - **Forwarded Headers:** Behind Nginx, Spring Boot must trust `X-Forwarded-*` headers (`SERVER_FORWARD_HEADERS_STRATEGY=framework`) so generated URLs (e.g., `/media/...` from `MediaController`) preserve the public scheme and port (`$http_host`), and rate limiting (`RATE_LIMIT_TRUST_PROXY=true`) tracks real client IPs instead of Nginx's container IP.
   - **WebSockets:** Nginx must explicitly set HTTP/1.1 plus `Upgrade` and `Connection "upgrade"` headers on `/ws/`.

3. **Persistence & Resource Sizing**
   - Database data (`/var/lib/mysql`) and user uploads (`/app/uploads`) must live in **named Docker volumes** so container recreates never wipe data.
   - On a shared VPS (especially with `0B` swap), cap JVM memory (`JAVA_TOOL_OPTIONS="-Xms256m -Xmx768m"`) so a new backend cannot OOM-kill other running client containers.

4. **Blast-Radius Isolation on Shared Servers**
   - Always inspect running containers, bound ports, RAM, and disk **before** touching anything.
   - Use a separate Docker Compose project (`-p menaleab-test`), network (`menaleab_net`), volumes (`menaleab_db_data`, `menaleab_uploads`), and non-conflicting ports (`8092`, `8093`).

---

## 3. The Real Deployment Flow We Executed

Below is the exact step-by-step flow used to deploy `MenaLeabTest` onto the VPS (`38.242.243.27`) for public testing without modifying GitHub Actions workflows or touching any existing client service.

### Step 1: Pre-Deploy Code & Config Audit
Before building images, we audited the 3 projects (`backend-spring-boot`, `admin_panel_flutter_web`, `frontend-flutter-pos`) and fixed deployment blockers:
- **Flutter Web `dart:io` Safety:**
  - Added `!kIsWeb` guard in `frontend-flutter-pos/lib/features/pos/services/print_service.dart` so macOS browsers don't call `Directory.systemTemp` / `Process.run('open', ...)`.
  - Added `kIsWeb` guard in `frontend-flutter-pos/lib/features/reports/services/report_file_saver.dart` before calling `Platform.environment`.
  - Restricted Web to `PrinterTransportType.pdfDriver` in `frontend-flutter-pos/lib/features/pos/services/printing/printer_platform_support.dart` so Web never invokes `dart:io` TCP `Socket.connect`.
- **Same-Origin Web Config:**
  - Updated `AppConfig` in both `admin_panel_flutter_web` and `frontend-flutter-pos` to support `--dart-define=USE_SAME_ORIGIN=true` (`Uri.base.origin` on `kIsWeb`), while keeping `http://localhost:8081` as the local dev default.
  - Updated `backend-spring-boot/src/main/resources/application.yml` to use `server.port: ${SERVER_PORT:8081}`.
- **Unit Tests Verified:**
  - Ran `flutter test test/printer_platform_support_test.dart test/daily_report_export_test.dart` (`44 passed`).
  - Ran `flutter test test/auth_session_test.dart test/url_routing_test.dart` (`15 passed`).

### Step 2: Read-Only VPS Inspection (Zero-Touch Pre-Flight)
Before writing or transferring anything to the VPS, we ran read-only checks on `root@vmi3070209`:
- `docker ps -a`, `docker images`, `docker network ls`, `docker volume ls` — confirmed `kaknnea-admin` owned ports `80`/`443`, `kaknnea-admin-uat` owned `127.0.0.1:8088`, and `kaknnea-qrmenu-backend` owned `8090`.
- `ss -tulpn` — confirmed ports `8092` and `8093` were completely free.
- `free -h && df -h /` — confirmed `4.1 GiB` RAM available (`7.8 GiB` total, `0B` swap) and `128 GB` free disk space.
- Inspected `kaknnea-admin`'s `/etc/nginx/conf.d/default.conf` — confirmed live production proxied to `kaknnea-backend:8081`, so we matched internal port `8081` in our isolated stack.

### Step 3: Build & Package Container Images Locally
Because building Maven inside an empty container `.m2` cache was slow, we compiled locally with cached dependencies and packaged minimal runtime images (`deploy-test/`):
1. **Backend (`menaleab-backend:test`, `630MB`):**
   - Built fat JAR with local Maven & JDK 25: `mvn -B -DskipTests package` → `target/backend-1.0.0.jar`.
   - Packaged into `eclipse-temurin:25-jre` via `deploy-test/Dockerfile.backend`.
2. **Admin Web (`menaleab-admin-web:test`, `126MB`) & POS Web (`menaleab-pos-web:test`, `134MB`):**
   - Built release bundles: `flutter build web --release --dart-define=USE_SAME_ORIGIN=true`.
   - Packaged each `build/web/` + `deploy-test/nginx-web.conf` into `nginx:1.27-alpine` via `deploy-test/Dockerfile.web`.
3. **Validated Compose Config:**
   - Verified `docker compose -p menaleab-test -f deploy-test/docker-compose.test.yml --env-file deploy-test/.env.test.example config -q`.

### Step 4: Transfer & Start Isolated Stack on VPS (`deploy-test/deploy-menaleab-test.sh`)
Instead of triggering GitHub Actions (which manages the existing `kaknnea-*` production/UAT containers), the deploy script ran directly from laptop → VPS over SSH/SCP:
1. Exported and compressed the 3 images: `docker save ... | gzip -1 > menaleab-test-images.tar.gz`.
2. Uploaded the tarball, `docker-compose.test.yml`, and `.env.test.example` to `/opt/menaleab-test` on `38.242.243.27`.
3. Checked on the VPS that ports `8092` and `8093` were not already occupied by any other process.
4. Generated `/opt/menaleab-test/.env.test` (`chmod 600`) with random `DB_PASSWORD`, `DB_ROOT_PASSWORD`, `JWT_SECRET` (`openssl rand -base64 48`), `JAVA_TOOL_OPTIONS="-Xms256m -Xmx768m"`, and `CORS_ALLOWED_ORIGINS=http://38.242.243.27:8092,http://38.242.243.27:8093`.
5. Loaded the images (`docker load`) and started the isolated stack:
   ```bash
   docker compose -p menaleab-test -f docker-compose.test.yml --env-file .env.test up -d
   ```
6. Waited for `menaleab-mysql` and `menaleab-backend` (`GET /actuator/health`) to report `healthy`.
7. Hardened the fresh database by disabling the seeded `super.admin@kaknnea.local` account (`active = 0`, `token_version = token_version + 1`).

### Step 5: Post-Deploy Smoke Verification
After startup, we verified:
- `http://38.242.243.27:8092` (Admin Web) → `HTTP/1.1 200 OK` and `/actuator/health` → `{"status":"UP"}`.
- `http://38.242.243.27:8093` (POS Web) → `HTTP/1.1 200 OK` and `/actuator/health` → `{"status":"UP"}`.
- `https://kpos001.kaknnea.com/actuator/health` (existing client prod) → `{"status":"UP"}`, all `kaknnea-*` containers remained `Up 2 months`.
- `free -h` on VPS → `2.9 GiB` RAM still available.

---

## 4. Redeploying Updates Later

- **Rebuild & redeploy everything:**
  ```bash
  /home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/deploy-test/deploy-menaleab-test.sh
  ```
- **Skip build (if images are already built locally):**
  ```bash
  SKIP_BUILD=1 /home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/deploy-test/deploy-menaleab-test.sh
  ```
- **Tear down ONLY the test stack (keeps production/UAT untouched):**
  ```bash
  ssh root@38.242.243.27 'cd /opt/menaleab-test && docker compose -p menaleab-test -f docker-compose.test.yml down'
  # Add -v only if you want to wipe the menaleab_db_data and menaleab_uploads volumes
  ```

---

## 5. Common Interview Questions & Short Answers

1. **Why put Nginx in front of Flutter Web instead of serving it directly from Spring Boot?**
   - Nginx serves static files/Wasm/CanvasKit cleanly with gzip and cache headers (`no-cache` on `index.html`/`main.dart.js`/`flutter_bootstrap.js`, long cache on hashed/static assets), handles SPA `try_files $uri $uri/ /index.html;`, terminates TLS, and proxies `/api/`, `/media/`, and `/ws/` (WebSocket `Upgrade`) on the same origin so browsers don't hit CORS issues.

2. **How do you deploy a new version on a VPS that already runs client apps without risking downtime?**
   - First inspect ports (`ss -tulpn`), containers (`docker ps`), RAM/swap (`free -h`), and disk (`df -h`). Deploy under a separate Compose project, separate network, separate volumes, and unused ports, and set explicit memory caps (`-Xmx768m`) so the JVM cannot trigger an OOM kill on neighboring containers.

3. **Why did you set `SERVER_FORWARD_HEADERS_STRATEGY=framework` and `RATE_LIMIT_TRUST_PROXY=true`?**
   - Without `SERVER_FORWARD_HEADERS_STRATEGY=framework` (and `Host $http_host` + `X-Forwarded-*` in Nginx), Spring Boot constructs upload URLs without the external scheme/port. Without `RATE_LIMIT_TRUST_PROXY=true`, the backend's rate limiter sees every request coming from Nginx's internal Docker IP and shares one rate-limit bucket across all users.

4. **How is this test deploy different from your real production CI/CD pipeline?**
   - For this isolated public test DB, `FLYWAY_MIGRATE_ON_STARTUP=true` runs migrations automatically on a fresh `menaleab_pos` database, and images are pushed directly over SSH without touching GitHub Actions. In production (`deploy-prod.yml`), migrations run **out of band** before container startup with `FLYWAY_MIGRATE_ON_STARTUP=false` (so the app only validates and refuses to start on schema drift), traffic is served over HTTPS (`443`) with Let's Encrypt certs in `kaknnea-admin`, and containers use fixed subdomains in `CORS_ALLOWED_ORIGINS`.

5. **How would you switch this test stack from `http://<IP>:8092` to `https://<subdomain>` later?**
   - Because the Flutter Web builds use `USE_SAME_ORIGIN=true` (`Uri.base.origin`), no frontend rebuild is required — just point DNS `A` records to the VPS IP, issue TLS certs with Certbot, add HTTPS `server` blocks (with `/ws/` upgrade headers) in `kaknnea-admin`, update `CORS_ALLOWED_ORIGINS` in `/opt/menaleab-test/.env.test`, and recreate `menaleab-backend`.
