Implement production-grade **Offline POS Mode** for `MenaLeabTest/frontend_flutter_mobile_app` (Android & iOS phones/tablets; Flutter Web `kIsWeb` must remain online-only).

You MUST inspect and follow the proven architecture, edge-case fixes, and audit protections already built in:
- **Reference Frontend:** `MenaLeabTest/frontend-flutter-pos`
- **Existing Backend (already implemented — DO NOT break or duplicate endpoints):**
  - `MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/controller/OfflineSyncController.java` (`GET /api/pos/offline-sync/bootstrap`, `POST /api/pos/offline-sync/sales`)
  - `MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/service/SaleService.java` (`syncOfflineSale`)

---

## 1. Current State & Codebase Mapping (`frontend_flutter_mobile_app`)
Understand the exact differences before editing:
1. `frontend_flutter_mobile_app/pubspec.yaml` already has `pos_core_commons`, `dio`, `connectivity_plus`, `shared_preferences`, `flutter_secure_storage`, `uuid`, `esc_pos_utils_plus`, `print_bluetooth_thermal`, `mobile_scanner`. It is **MISSING**: `sqflite`, `sqflite_common_ffi`, `sqlite3_flutter_libs`, `path_provider`, `crypto`.
2. Mobile uses **different filenames/providers** than Desktop POS:
   - Store selection & features: `lib/core/providers/store_context_provider.dart` (Desktop uses `my_stores_provider.dart`)
   - Navigation shell: `lib/features/shell/app_shell.dart` (bottom tabs: `Home`, `Register`, `Tickets`, `Receipts`, `More`) + `lib/features/shell/more_page.dart` / `lib/features/shell/more_registry.dart`
   - Counter UI: `lib/features/pos/screens/register_page.dart`, `cart_page.dart`, `payment_page.dart` (`PaymentPage`), `held_tickets_page.dart`, `receipts_page.dart`, `receipt_detail_page.dart`, `shift_screen.dart`, `barcode_scan_page.dart`
   - Printing: `lib/features/pos/services/print_actions.dart` (`PrintActions.printSale` vs `printViewModel`) & `lib/core/services/printing/`
   - Runtime server URL config: `lib/features/auth/widgets/server_address_sheet.dart` / `ApiService.refreshBaseUrl()` (ensure `/api/health` probe & `OutboxSyncWorker` always respect updated `AppConfig.apiBaseUrl`!)
3. `mobile_pos` identity header (`ClientAppIdentity.mobilePos` in `lib/core/services/api_service.dart`) is already sent on requests.

---

## 2. Architecture & Required Components to Implement

### Phase A — Storage, Dependencies & Network Detection
1. **Dependencies (`pubspec.yaml`):**
   - Add `sqflite`, `sqflite_common_ffi` (for desktop/unit tests via `sqfliteFfiInit` + `databaseFactoryFfiNoIsolate`), `sqlite3_flutter_libs`, `path_provider`, `crypto`.
   - Use `OfflineDatabase` (`kaknnea_pos_offline.db` under `getApplicationSupportDirectory()`): Android/iOS use native `sqflite` (`databaseFactory`); Desktop/tests use FFI; `kIsWeb` throws `UnsupportedError`.
   - On `_openInternal()`, reset `IN_FLIGHT` `sync_outbox` rows back to `PENDING` for crash/power-cut recovery.
   - Tables required: `cached_products` (`PRIMARY KEY (store_id, id)`), `cached_categories`, `cached_payment_methods`, `cached_customers`, `cached_settings` (`store_id` PK), `offline_held_tickets`, `offline_sales`, `sync_outbox` (`client_ref UNIQUE`), `offline_sequence_counters`, `sync_metadata`.
   - Include `pruneSyncedHistory(retention: Duration(days: 30))` (never delete `PENDING`, `IN_FLIGHT`, or `CONFLICT` rows).
2. **`ApiService` (`lib/core/services/api_service.dart`) & `ConnectivityStatusNotifier` (`lib/core/providers/connectivity_provider.dart`):**
   - Throw a typed `NetworkUnavailableException` on true socket/DNS/connection timeouts (`SocketException`, `connectionError`, `connectionTimeout`, etc.) and notify `ConnectivityStatusNotifier.markOffline()` cleanly.
   - Wire `connectivity_plus` + active `/api/health` probing (`probeNow()`), backoff retries while offline, and on offline->online transition run single-flight FIFO `OutboxSyncWorker.drainNow()` + forced `BootstrapSyncService.syncNow(force: true)`.
   - **Important:** `ConnectivityStatusNotifier` and `OutboxSyncWorker` must skip background `Timer` / channel monitoring under `WidgetsBinding` tests (`_isWidgetTest`) so widget tests do not fail with pending timers.

### Phase B — Auth, Quick PIN, Store Context & Shift Continuity
1. **`OfflinePinStore` + `AuthNotifier` + `LoginScreen` + `main.dart`:**
   - Store salted 5,000-round SHA-256 Quick PIN hashes in `FlutterSecureStorage` (Android Keystore / iOS Keychain), NEVER plaintext PINs or passwords.
   - Enforce **5 failed attempts -> 5-minute lockout** and **7-day max offline profile lifetime** (`OfflinePinVerifyStatus.expired`).
   - In `main.dart`: on `ApiService.onDeviceTerminated`, call `OfflinePinStore.instance.clearAll()` and hide/block Offline PIN Unlock when `deviceRevokedProvider` is true.
   - On `ApiService.onUnauthorized`: if `isOfflineSession && !forcedRevoke`, do NOT wipe `sync_outbox` or log user out destructively; mark `reauthRequired: true` so the status chip shows **`Re-Login · N`** and sales drain once re-authenticated.
   - Warn before manual logout if `pendingCount > 0` or `conflictCount > 0`.
2. **Offline Metadata Fallbacks (`store_context_provider.dart`, `company_provider.dart`, `me_provider.dart`, `shift_provider.dart`):**
   - Cache permitted stores & `StoreFeatures` per `userId` in `SharedPreferences` (e.g., `cached_store_context_v1_$userId`) so switching users offline never leaks another user's store access or permissions.
   - Cache company profile in SQLite `cached_settings` so offline receipt headers stay accurate.
   - Cache active open shift per user (`SharedPreferences`) so mid-shift app restarts keep `isShiftOpen == true` (`ShiftNotifier` must NOT reset to `false` on `NetworkUnavailableException`!). On `closeShift`, auto-drain pending outbox rows first and warn if any remain unsynced/conflicted.

### Phase C — Sync Services & Mobile Counter Loop
1. **`BootstrapSyncService` & `OutboxSyncWorker`:**
   - `BootstrapSyncService`: call `GET /api/pos/offline-sync/bootstrap`, store snapshot atomically per `storeId`, apply a 10-minute `defaultAutoCooldown` for automatic runs while allowing `force: true` on reconnect and manual "Warm Offline Catalog".
   - `OutboxSyncWorker`: serialized single-flight FIFO drain posting to `POST /api/pos/offline-sync/sales` with `Idempotency-Key: clientRef`. Handle `401` (`reauthRequired`), `4xx` deterministic rejection (`CONFLICT` with error preserved), `5xx`/network (`PENDING` with exponential backoff + `nextAttemptAt`). Run `pruneSyncedHistory()` after drain.
2. **Catalog, Barcodes, Customers & Local Held Tickets:**
   - `ProductService` / `DemoProductService` / `CategoryService` / `CustomerService`: fall back to SQLite (`cached_products`, `cached_categories`, `cached_customers`) on `NetworkUnavailableException`. Support barcode/camera scan lookup (`barcode_scan_page.dart`) offline.
   - `HeldTicketService` & `held_tickets_page.dart`: create/resume/update **local held drafts** in `offline_held_tickets` with negative IDs (`-1`, `-2`, ...) and show a clear `"Offline Local"` badge. On `!kIsWeb`, `fetchHeldTickets()` returns local drafts when offline; releasing/modifying **server-held tickets (`id > 0`)** must rethrow offline instead of silently faking success.
3. **`CartState` (`cart_provider.dart`), `OfflineCheckoutService`, & `PaymentPage` (`payment_page.dart`):**
   - Clamp `CartState` invoice discount to `<= subtotal - itemDiscounts` (minor-unit integer math matching `SaleService.java` and `TaxCalculator`). Support `$0.00` comps (empty/zero payments) and modifier deltas.
   - Complete local checkout atomically in `OfflineCheckoutService` (`offline_sales` + `sync_outbox` + best-effort local stock decrement on `cached_products`), restoring `customerName` from `cached_customers`.
   - **Mobile-specific `PaymentPage` guards:**
     - Block Dining Session settlement (`_paySession` / `widget.sessionId != null`) when offline with a clear user-facing error (`Online connection required to settle table bill`).
     - Block Credit (`Pay Later`), Loyalty reward redemption (disable Redeem offline, keep Clear enabled), Dynamic KHQR, and server-held tickets (`widget.heldTicketId > 0`) when offline via a guard helper (`_throwIfNotOfflineEligible`).
     - Support Cash, Static Shop QR, Manual Card, and `$0.00` comps offline.
4. **Offline Printing, Receipts Tab & Sync Queue Screen:**
   - Update `PrintActions` (`print_actions.dart`) so after offline checkout OR tapping Reprint on `receipt_detail_page.dart` for an offline/unsynced sale, it builds a `ReceiptViewModel` from the local `OfflineSaleRecord` + `cached_settings` (never calling `GET /api/sales/{id}/receipt` while offline!). Verify Bluetooth (`print_bluetooth_thermal`) & Wi-Fi raw TCP printing still work offline.
   - Update `ReceiptNotifier` (`receipts_page.dart` / `receipt_detail_page.dart`) to list/merge `offline_sales` filtered by `StoreScopedReads.currentStoreId` without throwing errors offline.
   - Add a `ConnectivityStatusChip` / status indicator in POS header/app bar and an **Offline Sync Queue Screen** (accessible from `MorePage` / chip tap) showing `PENDING`, `IN_FLIGHT`, `CONFLICT`, synced history, manual **Warm Offline Catalog**, and **Sync Now**.

---

## 3. Mandatory Safeguards (Learned from Previous Bugs & Audits)
Verify EVERY one of these before finishing:
1. **Multi-store SQLite isolation:** Filter `listOfflineSales({storeId})` and `listHeldTickets({storeId})` by active `storeId`; key `cached_products` by `(store_id, id)` and `cached_settings` by `store_id`.
2. **NO silent fallback masking online errors:** Only fall back to SQLite/local draft on `NetworkUnavailableException` (or explicit offline session), NEVER on `400/403/409/500` server errors! Keep `useApiCartService` / `enableHeldTicketSync` / `useApiTableService` online-first when internet is healthy.
3. **Accounting & underpayment:** Never submit negative totals or paid amounts < `grandTotal` unless `$0.00` comp; always send `clientRef` UUID (`widget` generates fresh `_clientRef` per checkout attempt).
4. **Intentionally Online-Only (keep blocked offline with clear messages):**
   - Multi-terminal Table / Dining Sessions (`_paySession`)
   - Customer Credit (`Pay Later`), Loyalty Redemption, Dynamic Bank KHQR, Refunds & Voids
   - Inventory (PO, Transfers, Counts, Adjustments), Finance Entries, Reports (~18 screens), Employee/Role/Settings/Device Admin.

---

## 4. Verification Requirements
1. Create a dedicated regression suite in `frontend_flutter_mobile_app/test/offline/`:
   - `offline_database_test.dart` (CRUD, `(store_id, id)` multi-store isolation, `IN_FLIGHT -> PENDING` crash recovery, `pruneSyncedHistory`)
   - `offline_pin_store_test.dart` (salted hash, 5-attempt lockout, 7-day expiry, `clearAll` revocation)
   - `outbox_sync_worker_test.dart` (FIFO drain, `Re-Login` on 401, `CONFLICT` on 4xx, retry backoff on 5xx, reconnect force bootstrap)
   - `offline_checkout_and_print_test.dart` (`OfflineCheckoutService` math parity, `$0.00` comp, `PaymentPage` offline eligibility guards including `_paySession`, `PrintActions` offline local `ReceiptViewModel`)
2. Run and ensure **zero failures**:
   - `cd MenaLeabTest/frontend_flutter_mobile_app && /home/luffy/development/flutter/bin/flutter analyze lib/` (0 `error •` issues)
   - `cd MenaLeabTest/frontend_flutter_mobile_app && /home/luffy/development/flutter/bin/flutter test test/offline/ --reporter compact`
   - `cd MenaLeabTest/frontend_flutter_mobile_app && /home/luffy/development/flutter/bin/flutter test --reporter compact`
