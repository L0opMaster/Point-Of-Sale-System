# KAKNNEA POS — Multi-Platform Offline Workflow & Interview Guide

---

## Part 1: Offline Workflow (Desktop, Mobile/Tablet, Web Server)

### 1.1 End-to-End Lifecycle

```text
[1. ONLINE WARM-UP]
  Staff logs in online
    -> BootstrapSyncService calls GET /api/pos/offline-sync/bootstrap
    -> Stores products, categories, payment methods, customers, tax/currency rules
       into local SQLite (kaknnea_pos_offline.db)
    -> OfflinePinStore saves salted SHA-256 Quick PIN hash (7-day expiry)

[2. INTERNET DISCONNECTS]
  connectivity_plus detects link drop OR Dio throws NetworkUnavailableException
    -> ConnectivityStatusNotifier switches app state to Offline
    -> If locked/restarted: staff unlocks via Offline Quick PIN
    -> Cashier sells (Cash / Static QR / Manual Card / $0.00 Comp),
       uses local held drafts (negative IDs), Café waiting numbers (1-100),
       and prints ESC/POS thermal receipts locally
    -> OfflineCheckoutService writes in SQLite:
         1) offline_sales (local receipt record)
         2) sync_outbox (status = PENDING, UUID clientRef)
         3) cached_products (best-effort stock deduction)

[3. INTERNET RECONNECTS]
  connectivity_plus + /api/health probe passes -> OutboxSyncWorker.drainNow() (FIFO)
    -> If JWT expired -> chip displays "Re-Login · N" (queued sales stay safe)
    -> Sends sale to SaleService.syncOfflineSale (idempotent by clientRef)
    -> Marks outbox row SYNCED + attaches server_sale_id & server invoice number
    -> Runs BootstrapSyncService.syncNow(force: true) to refresh catalog & stock
```

---

### 1.2 Dependencies, Plugins & Packages by Platform

#### A. Shared Flutter Core (Desktop + Mobile/Tablet)
From `frontend-flutter-pos/pubspec.yaml`:
- **State & Shared Models:** `flutter_riverpod: ^2.4.9`, `pos_core_commons` (`../packages/pos_core_commons`)
- **Networking & Connectivity:** `dio: ^5.3.3`, `connectivity_plus: ^5.0.2`
- **Utilities & Lightweight Storage:** `uuid: ^4.2.1`, `crypto: ^3.0.8`, `path_provider: ^2.1.5`, `path: ^1.8.3`, `shared_preferences: ^2.2.2`
- **Receipts & Caching:** `esc_pos_utils_plus: ^2.0.4`, `pdf: ^3.10.4`, `printing: ^5.12.0`, `cached_network_image: ^3.3.0`

#### B. Desktop (Windows, macOS, Linux)
- **Embedded SQLite:**
  - `sqflite_common_ffi: ^2.4.0+3` (`databaseFactoryFfi`)
  - `sqlite3_flutter_libs: ^0.6.0+eol` (bundles native `sqlite3`; clients do not install SQLite separately)
- **Secure Secret Storage:** `flutter_secure_storage: ^10.0.0` (Windows Credential Manager / macOS Keychain / Linux secret service)
- **Thermal Printers & Hardware:** `win32: ^5.13.0`, `ffi: ^2.1.0`, `image: ^4.3.0` (Windows raw spooler ESC/POS), `flutter_pos_printer_platform_image_3: ^1.2.4` (USB / LAN printers)

#### C. Mobile & Tablet (Android, iOS / iPadOS)
- **Embedded SQLite:** `sqflite: ^2.4.2+1` (`sqflite_android` / `sqflite_darwin` native SQLite via `databaseFactory`)
- **Secure Secret Storage:** `flutter_secure_storage: ^10.0.0` (Android Keystore / iOS Keychain)
- **Mobile/Tablet Hardware:** `print_bluetooth_thermal: ^1.2.1`, `flutter_pos_printer_platform_image_3: ^1.2.4`, `mobile_scanner: ^7.4.0` (camera barcode scan), `permission_handler: ^11.2.0`

#### D. Web Server & Web Browser
- **Backend Server (`backend-spring-boot/pom.xml`):**
  - Spring Boot `3.5.16` (Java `25`), `spring-boot-starter-web`, `spring-boot-starter-data-jpa`, `spring-boot-starter-security`, `spring-boot-starter-actuator` (`/api/health`)
  - `mysql-connector-j`, `flyway-core`, `flyway-mysql` (`V223__offline_sync_audit_columns.sql`), `jjwt` `0.11.5`
- **Flutter Web (`flutter build web`):**
  - **Currently Online-Only:** `OfflineDatabase` rejects `kIsWeb` (`UnsupportedError`).
  - **Optional Web-Offline Stack *(not installed today)*:** `sqflite_common_ffi_web` (`sqlite3.wasm` + IndexedDB/OPFS) + Service Worker over **HTTPS** + browser `window.print()` fallback.

---

### 1.3 What You Must Know
1. **Browser "Install App" (PWA) != Desktop Offline App:** Installing the web URL as a Chrome/Edge shortcut still runs with `kIsWeb == true` and will **not** use native SQLite offline. Offline desktops/tablets must install the compiled native build pointed at your server (`--dart-define=API_BASE_URL=https://api.yourdomain.com`).
2. **Idempotency (`clientRef`):** Every offline transaction carries a client UUID so flaky reconnects never create duplicate sales in MySQL.
3. **Crash Recovery:** On startup, `OfflineDatabase._openInternal()` resets any `IN_FLIGHT` outbox rows back to `PENDING` so sudden power cuts never drop a sale.
4. **Shift-Open Boundary:** Mid-shift internet drops work uninterrupted; however, opening a **brand-new shift offline** when `requireShiftForSales = true` is currently online-only (`ShiftService.openShiftInStore`).
5. **Security Boundaries:** Offline PIN hashes use salted 5,000-round SHA-256 in `FlutterSecureStorage`, lock out after 5 failed guesses for 5 minutes, expire after **7 days** without online sign-in, and wipe on device termination (`ApiService.onDeviceTerminated`).
6. **Multi-Store & Z-Report Safeguards:** SQLite isolates products, sales, and held drafts by `store_id`. When syncing late after a shift Z-report closed, `SaleService.syncOfflineSale` re-attributes cleanly (`SHIFT_REATTRIBUTED_FROM`), enforces `OFFLINE_UNDERPAID`, and audits `OFFLINE_PRICE_DIFF`, `OFFLINE_DISCOUNT_OVER_LIMIT`, and `OFFLINE_CASHIER`.

---

### 1.4 Advantages, Disadvantages & Recommendation Matrix

| Platform | Advantages | Disadvantages | Recommend When |
| :--- | :--- | :--- | :--- |
| **Desktop** *(Windows / macOS / Linux)* | • Crash-safe local SQLite file<br>• Silent USB / LAN / Windows raw ESC/POS printing + cash drawer kick<br>• Keyboard/barcode-gun ergonomics | • Must compile & install per OS<br>• Needs 1 online login first + online shift open | **Fixed cashier counters** (minimarts, cafés, retail shops) with PCs, thermal printers, and unstable internet. |
| **Mobile & Tablet** *(Android / iOS / iPadOS)* | • Same full SQLite offline queue (`sqflite`)<br>• Battery survives brief power cuts<br>• Camera scanner + Bluetooth thermal printing | • Offline tablets don't share live held tickets/tables with each other until online<br>• Needs store/APK distribution | **Cafés, food trucks, pop-ups, queue-busting counters** using iPads/Android tablets + Bluetooth printers. |
| **Web Server + Browser** | • Zero install, instant updates<br>• Ideal for management/reports/inventory across branches | • Online-only today (`kIsWeb` blocked)<br>• Even with IndexedDB/WASM: cache clearing can delete unsynced sales & no raw drawer kick | **Owners, accountants, back-office admins**, or counters with guaranteed wired/fiber + backup 4G internet using PDF print. |

---

## Part 2: Interview Questions & Answers (KAKNNEA POS Offline System)

### Q1. Give a 60-second overview of how you designed offline mode in this POS.
**Answer:**
> "We implemented a **local-first Outbox architecture** in Flutter backed by embedded SQLite (`kaknnea_pos_offline.db`) and synced idempotently to a Spring Boot + MySQL backend.
> When online, `BootstrapSyncService` downloads store-scoped master data—products, barcodes, modifiers, tax rules, payment methods, and customers—into SQLite. When the internet drops (detected by `connectivity_plus` and `Dio` network exceptions), cashiers keep unlocking via an OS-secured salted SHA-256 Quick PIN, completing Cash/Static-QR/Manual-Card sales, printing local ESC/POS receipts, and writing sales + stock deductions atomically into `offline_sales` and `sync_outbox`. When internet returns, an active `/api/health` probe triggers `OutboxSyncWorker` to drain `sync_outbox` strictly in FIFO order using a UUID `clientRef` for idempotency."

---

### Q2. Why did you choose the Transactional Outbox Pattern instead of syncing directly in checkout?
**Answer:**
> "If a checkout writes to local sales history in one step and tries to queue/call the API separately, a crash or power cut between the two steps causes lost or phantom sales. Instead, inside a single SQLite write (`OfflineCheckoutService`), we write the local receipt (`offline_sales`), queue the exact sync payload (`sync_outbox` with `status = PENDING`), and update local cached stock. Even if the PC loses power mid-request (`status = IN_FLIGHT`), `OfflineDatabase._openInternal()` recovers `IN_FLIGHT` rows back to `PENDING` on restart so nothing is ever lost."

---

### Q3. How do you prevent duplicate sales when Wi-Fi disconnects halfway through syncing?
**Answer:**
> "Every offline sale generates a client-side UUID called `clientRef` (`uuid` package) stored with a `UNIQUE` constraint in SQLite `sync_outbox` and synced to Spring Boot (`SaleService.syncOfflineSale`). On the server, `clientRef` acts as an idempotency key—if the response timed out on Wi-Fi and the outbox worker retries the same payload, the backend recognizes the existing `clientRef` and returns the already-committed sale instead of creating a duplicate invoice or deducting stock twice."

---

### Q4. Which features did you intentionally keep ONLINE-ONLY, and why?
**Answer:**
> "Making all ~88 ERP screens work offline would cause distributed data corruption across terminals. We kept **front-of-house selling (~12 capabilities)** offline and intentionally blocked features that require strict server-side locks or live third-party confirmation:
> 1. **Customer Credit (`Pay Later`) & Loyalty Redemption** — prevents double-spending credit limits or points across two offline registers.
> 2. **Dynamic Bank KHQR** — bank webhook confirmation requires internet.
> 3. **Refunds & Voids** — prevents refunding an invoice already voided on another terminal.
> 4. **Multi-terminal Table / Dining Sessions & Inventory Transfers/Counts** — rely on server FEFO batch locks and live table concurrency."

---

### Q5. How does offline authentication work safely without storing user passwords offline?
**Answer:**
> "We never store plain passwords or offline PINs in plaintext. While online, the staff member sets a Quick PIN. `OfflinePinStore` generates a random salt, hashes the PIN with **5,000 rounds of SHA-256** (`crypto`), and stores it in OS hardware-backed secure storage (`flutter_secure_storage` -> Android Keystore / iOS Keychain / Windows Credential Manager). We also enforce a **5-attempt / 5-minute lockout**, a **7-day max offline lifetime** requiring periodic online re-authentication, and call `clearAll()` immediately if the terminal/device is revoked (`onDeviceTerminated`). If an offline cashier's JWT expires before reconnect, `OutboxSyncWorker` pauses cleanly and the header shows `Re-Login · N` so pending sales drain as soon as someone signs back in."

---

### Q6. What happens if an offline sale syncs 2 days later after the store's Z-Report / shift already closed?
**Answer:**
> "You must never mutate cash drawer totals inside an already-closed Z-report, because accounting numbers wouldn't match what the manager audited two days ago. In `SaleService.syncOfflineSale`, if the original shift is closed, the backend re-attributes accounting cleanly (`SHIFT_REATTRIBUTED_FROM`), preserves the exact `requestedUnit` paid amounts recorded by the terminal, rejects tampered underpayments (`OFFLINE_UNDERPAID`), and records audit flags like `OFFLINE_PRICE_DIFF`, `OFFLINE_DISCOUNT_OVER_LIMIT`, and `OFFLINE_CASHIER:<email>` so management has a complete audit trail."

---

### Q7. How do Desktop, Mobile/Tablet, and Web differ in your SQLite layer?
**Answer:**
> "In `OfflineDatabase`, one shared schema and repository API supports all native platforms cleanly:
> - **Desktop (Windows/macOS/Linux):** uses `sqflite_common_ffi` (`databaseFactoryFfi`) + `sqlite3_flutter_libs` so the native SQLite engine ships inside the app.
> - **Mobile & Tablet (Android/iOS):** uses the native `sqflite` plugin (`sqflite_android` / `sqflite_darwin`).
> - **Web (`kIsWeb`):** intentionally throws `UnsupportedError` today because browsers cannot run native `dart:ffi` SQLite, browser cache/Incognito clearing can wipe unsynced `sync_outbox` receipts, and browsers cannot silently drive USB/Bluetooth raw ESC/POS printers and cash drawers. Web is positioned for online-only back-office/admin access unless `sqflite_common_ffi_web` (WASM + OPFS/IndexedDB) + Service Worker is specifically required."

---

### Q8. How did you prevent data leaks between stores on a shared terminal?
**Answer:**
> "Multi-store terminals isolate cached and offline records by `store_id`: `cached_products` uses a composite primary key `(store_id, id)`, `cached_settings` keys by `store_id`, and `listOfflineSales` / `listHeldTickets` filter by the active `StoreScopedReads.currentStoreId`. Store-scoped user permissions (`myStoresProvider`) are also cached per `userId` in `SharedPreferences` so switching staff users offline never exposes another user's store access."

---

### Q9. How did you verify tax and pricing parity between offline Flutter and online Spring Boot?
**Answer:**
> "We aligned client-side `TaxCalculator` and `OfflineCheckoutService` with Spring Boot's `SaleService` using integer minor-unit math (`Money.toMinor`) so rounding, tax-inclusive vs tax-exclusive pricing, modifier deltas (`modifierPriceDelta`), cart discount clamping, and `$0.00` complimentary sales match identically. We backed this with **995** backend unit tests (excluding DB integration suites), **30** dedicated Flutter offline regression tests, and **2,535** full Flutter suite tests (3 pre-existing skipped, 0 failed)."

---

### Q10. (HR / Behavioral) If a client complains "Web Install App didn't work offline" or "We have no internet even at 8 AM opening," how do you respond?
**Answer:**
> "I separate expectation vs architecture clearly:
> 1. **Web vs Installed App:** A browser PWA shortcut still runs inside the browser sandbox without native SQLite or cash-drawer printing, so cashier counters get the native Desktop (`.exe`/`.dmg`) or Tablet (`.apk`/`.ipa`) installer configured to our cloud `API_BASE_URL`.
> 2. **8 AM Cold-Start Edge Case:** Right now, mid-shift internet loss is 100% covered, while opening a brand-new shift offline requires internet when `requireShiftForSales = true`. I already scoped **Tier-2 Offline Open Shift** (storing `shifts.client_ref` — DB column ready in `V223` — and chaining `SHIFT_OPEN` ahead of `SALE` in the FIFO outbox) so we can enable full-day zero-internet opening cleanly if a client's site requires it."
