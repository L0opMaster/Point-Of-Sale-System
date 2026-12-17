# Implementation Plan — Offline-First Mode (`frontend-flutter-pos` + `backend-spring-boot`)

## Goal Description

Enable [`frontend-flutter-pos`](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/frontend-flutter-pos) to continue operating seamlessly when the internet connection to [`backend-spring-boot`](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/backend-spring-boot) drops, based on the confirmed architecture choices:

- **Target App:** Desktop/Tablet POS (`frontend-flutter-pos`), keeping shared identity/JWT helpers reusable in [`pos_core_commons`](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/packages/pos_core_commons).
- **Model:** **Client Offline-First** — local SQLite (`drift`) read-cache + persistent FIFO outbox sync queue, reconciling to the cloud backend automatically when connectivity returns.
- **Offline Capabilities:**
  1. Unlock and operate an active session while offline using a cached staff **offline PIN** (verified locally without hitting `/api/auth/login`).
  2. Browse categories/products, scan barcodes, apply modifiers/discounts, calculate totals & taxes, attach cached customers, hold/resume local tickets, open/close/pay walk-in cash or external/manual QR/card payments, and print ESC/POS thermal receipts (`OUTBOX-...` / `OFFLINE-...` reference).
  3. Automatically drain the outbox queue once back online with idempotency (`clientRef`), chronological ordering, and a clear Sync & Conflict Inspector UI.

### What Exists Today vs. What Is Missing

| Area | Current State in Codebase | Gap for Offline Mode |
| --- | --- | --- |
| Connectivity | `connectivity_plus` is in `pubspec.yaml`; [`status_bar.dart`](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/frontend-flutter-pos/lib/features/pos/widgets/status_bar.dart#L12-L22) has a stub `online` flag, and [`app_config.dart`](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/frontend-flutter-pos/lib/core/config/app_config.dart#L13-L16) notes no live connectivity monitor drives requests. | Need dual-layer reachability monitor (interface status + lightweight `/api/health` / `actuator/health` probe) driving an app-wide `connectivityStatusProvider`. |
| Local Storage | Only `SharedPreferences` + `FlutterSecureStorage` ([`auth_token_store.dart`](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/frontend-flutter-pos/lib/core/services/auth_token_store.dart), `CartState`, `LocalHeldTicketService`). | Need relational SQLite (`drift` + `sqlite3_flutter_libs`) for 10,000+ SKUs/barcodes, transactional cart->sale->outbox writes, cached customers, and queued receipt history. |
| Auth & JWT | [`AuthNotifier._initializeAuth`](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/frontend-flutter-pos/lib/core/providers/auth_provider.dart#L13-L32) wipes cached auth if `isJwtExpired(token)` is true; `access-token-minutes: 720` (12h) in [`application.yml`](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/backend-spring-boot/src/main/resources/application.yml#L75). | Need offline PIN verification (salted PBKDF2/Argon2 or SHA-256 + salt hash stored in `FlutterSecureStorage`) so cashiers can lock/unlock or restart offline; on reconnect, prompt silent/interactive re-auth before flushing outbox. |
| Checkout & Sync | [`payment_screen.dart`](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/frontend-flutter-pos/lib/features/pos/screens/payment_screen.dart#L1043-L1083) always performs two online round-trips (`createSale` -> `paySale`) and reloads totals from the server. | Need local offline sale finalization + single atomic outbox payload synced via an idempotent backend batch/replay path (`POST /api/pos/offline-sync/sales`) preserving `clientCreatedAt`, `offlineReceiptNumber`, and active shift attribution. |
| Idempotency | [`SaleService.create`](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/service/SaleService.java#L172-L182) and `/pay` already deduplicate via `clientRef` / `Idempotency-Key`. | Backend `SaleService.create` currently rejects/fails sync if an item went out of stock (`INSUFFICIENT_STOCK`), if a shift closed remotely, or if offline receipt numbers / offline timestamps need auditing. Need explicit offline replay reconciliation rules. |

---

## Architecture Overview

```mermaid
flowchart LR
    UI["POS UI / PaymentScreen / Barcode Scanner"]
    Net["Reachability Monitor (connectivity_plus + /actuator/health ping)"]
    DB[("Local SQLite (Drift)\n- Catalog / Modifiers / Tax\n- Customers / Payment Methods\n- Local Held Tickets\n- Offline Sales & Receipts\n- Outbox Sync Queue")]
    Printer["Local Thermal Printer (ESC/POS / Windows / BT / LAN)"]
    Engine["Outbox Sync Worker (FIFO, Exponential Backoff)"]
    API["Spring Boot Backend\nPOST /api/pos/offline-sync/sales\nGET /api/pos/offline-sync/bootstrap"]

    UI -->|"Online: direct HTTP + update cache"| API
    UI -->|"Offline: write atomically"| DB
    UI -->|"Always works locally"| Printer
    Net -->|"Signals Online"| Engine
    Engine -->|"Reads PENDING items"| DB
    Engine -->|"Idempotent Replay (clientRef)"| API
    API -->|"Reconciled IDs + Conflicts"| Engine
    Engine -->|"Mark SYNCED / CONFLICT"| DB
```

---

## How Online & Offline Work Together (Online Is Never Disabled)

Implementing offline capability does **not** disable or replace online mode. Instead, `frontend-flutter-pos` runs **Online-First with Automatic Offline Fallback**:

| Feature / Flow | When Online (Normal Internet) | When Offline (Internet Down) | When Internet Returns |
| --- | --- | --- | --- |
| **Catalog, Prices & Tax** | Live API + background SQLite cache refresh | Reads latest cached SQLite snapshot | Delta sync refreshes any price/menu changes |
| **Checkout & Payment** | Direct `createSale` + `paySale` -> instant `INV-...` | Saves locally (`OFF-...`) + prints receipt + queues in `SyncOutbox` | Worker replays `SyncOutbox` -> server assigns `INV-...` |
| **Tables, KDS & Waiter Orders** | 100% live backend + WebSocket (`NEW_ORDER`, table lock) | Cross-device table sync & KDS paused (banner shown); single-device local hold works | Reconnects WebSocket + refreshes live table/KDS state |
| **Loyalty & Rewards** | 100% live earn + redeem | Attach cached customer for delayed earn on sync; redemption paused | Points awarded when queued sales sync |
| **KHQR / Dynamic Bank QR** | 100% live dynamic QR verification | Static QR / manual cashier confirmation fallback | Recorded as `QR` payment on sync |
| **Held Tickets** | Synced via `/api/pos/open-tickets` (`ApiHeldTicketService`) | Saved locally in SQLite (`OfflineHeldTickets`) | Local tickets settled offline sync via `/offline-sync/sales` |
| **Auth & Login** | Normal email/password JWT login + refreshes Offline PIN cache | Offline PIN unlocks cached cashier profile cleanly | Resumes sync (prompts re-login only if JWT expired) |

> [!NOTE]
> Unlike the current static booleans in [`app_config.dart`](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/frontend-flutter-pos/lib/core/config/app_config.dart#L40-L65) (`enableHeldTicketSync`, `useApiCartService`, `useApiTableService` which forced *either* all-online *or* all-local), the offline architecture switches **per operation at runtime** based on `connectivityStatusProvider` and `NetworkUnavailableException`.

---

## User Review Required

> [!IMPORTANT]
> **1. Stock Deduction & Overselling While Offline (Confirmed Policy):**
> Because you selected *"Allow offline selling with server reconciliation on sync"*, when a cashier sells an item offline whose live server stock hit `0` on another terminal, the customer has already paid and left with the receipt. During outbox replay, **the backend must NOT reject and discard a paid offline sale** due to `Insufficient stock`:
> - Backend offline sync should deduct stock allowing a **flagged negative balance / variance log** (or `STOCK_VARIANCE` audit alert for the store manager) rather than failing the accounting ledger.
> - While offline, POS displays cached local stock (`cachedQty - pendingOfflineQty`) as a visual warning badge only.

> [!IMPORTANT]
> **2. Official Invoice Numbers vs. Offline Receipt Reference:**
> Global sequential `invoiceNumber` (`INV-...` / `SR-...`) can only be safely issued without gaps or collisions by the backend database.
> - Offline receipts will print an unmistakable local reference: `OFF-{shortTerminalId}-{YYYYMMDD}-{localSeq}` (e.g. `OFF-T1A2-20261216-0004`) plus store header, items, tax, and payment breakdown.
> - Once synced, the server assigns the official `invoiceNumber` and links `offlineReceiptRef = OFF-...` on `Sale` so auditors can trace physical customer paper back to the synced transaction (`V223`).

> [!WARNING]
> **3. Multi-Terminal / Online-Only Features While Offline:**
> Features that require shared live state across multiple devices **cannot safely run purely client-offline** without split-brain conflicts and must gracefully degrade/block with an explicit *"Requires internet connection"* banner:
> - Cross-device restaurant floor table locking, KDS live prep status, Waiter->POS ticket handoff, QR customer self-ordering, **Gift card / Loyalty point redemption** (loyalty earn/redeem requires live balance checks; offline cashiers can attach a cached customer ID so points are awarded on sync), **online KHQR/ABA dynamic bank verification** (cashier can record manual/static QR confirmation), and **manager live remote approvals**.

> [!CAUTION]
> **4. Offline Authentication & 12-Hour JWT Window:**
> [`application.yml`](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/backend-spring-boot/src/main/resources/application.yml#L75) currently sets `access-token-minutes: 720` (12 hours). If a cashier signs in Monday morning, goes offline Monday afternoon, and restarts Tuesday morning, their JWT is expired (`isJwtExpired(token) == true`), and the backend **cannot** accept an expired JWT for security reasons.
> - **Plan behavior:** Offline PIN lets the user unlock the **local POS UI** and keep ringing up into the local Outbox Queue indefinitely while offline. When connectivity returns, if the JWT has expired (or 401 is returned), the Sync Worker **pauses (without clearing the queue!)** and prompts the user to re-enter their password once to obtain a fresh JWT, then immediately drains all queued sales.

---

## Proposed Changes

Implement in **6 ordered phases** so each layer is testable in isolation and safe behind an AppConfig/feature flag until complete.

---

### Phase 1: Reachability & Network Layer (`frontend-flutter-pos` + `pos_core_commons`)

Replace the static UI flag with real reachability detection and prevent [`ApiService`](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/frontend-flutter-pos/lib/core/services/api_service.dart) from destroying local offline sessions on transient network errors.

#### [NEW] `connectivity_provider.dart` (`frontend-flutter-pos/lib/core/providers/connectivity_provider.dart`)
- Listen to `Connectivity().onConnectivityChanged` (`connectivity_plus`).
- **Real server reachability probe:** Wi-Fi/Ethernet can stay connected even when the router loses ISP internet or the Spring Boot host is down. Debounce probes (`GET /actuator/health` with a short `3s` timeout) on interface changes, failed `DioExceptionType.connectionError` / `connectionTimeout`, and periodic backoff (`15s`–`30s` when offline).
- Expose `ConnectivityState { online, offline, syncing, pendingCount, conflictCount }`.

#### [MODIFY] [`api_service.dart`](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/frontend-flutter-pos/lib/core/services/api_service.dart)
- Distinguish **network unavailability** (`connectionTimeout`, `sendTimeout`, `receiveTimeout`, `connectionError`, `SocketException`) from server rejections (`4xx`/`5xx`) via a typed `NetworkUnavailableException`.
- On `401 Unauthorized`: if there are pending items in the local outbox, pause sync and raise a session-expired re-auth prompt rather than deleting local unsynced business data.

#### [MODIFY] [`status_bar.dart`](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/frontend-flutter-pos/lib/features/pos/widgets/status_bar.dart) & [`pos_screen.dart`](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/frontend-flutter-pos/lib/features/pos/screens/pos_screen.dart)
- Wire live `connectivityStatusProvider` into the POS header / status bar:
  - Green `Online` chip + `Synced`
  - Amber `Syncing (N)` indicator while draining outbox
  - Red/Amber `Offline · N pending` chip (clickable to open the Sync Queue & Conflict drawer).

---

### Phase 2: Local Relational Database & Master-Data Sync (`frontend-flutter-pos`)

Replace ad-hoc `SharedPreferences` blobs for business data with an encrypted/structured SQLite database using **Drift** (`drift` + `sqlite3_flutter_libs` + `drift_dev`).

#### [MODIFY] [`pubspec.yaml`](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/frontend-flutter-pos/pubspec.yaml)
- Add `drift`, `sqlite3_flutter_libs`, and `dev_dependencies: drift_dev`. (Cross-platform: works natively on Linux, Windows, macOS, Android, iOS without platform channel quirks.)

#### [NEW] `app_database.dart` (`frontend-flutter-pos/lib/core/storage/app_database.dart`)
Normalized Drift tables (plus `schemaVersion` & migrations):
1. `CachedStores` & `CachedRegisters` & `CachedSettings` (per-store `taxMode`, `globalTaxRate`, `pricesIncludeTax`, business receipt header, currency & `khrUsdRate`, `offlineEnabled` flag).
2. `CachedCategories` & `CachedProducts` (indexed on `id`, `storeId`, `barcode`, `sku`, `categoryId`, `nameEn`, `nameKm`, `price`, `taxRate`, `trackInventory`, `cachedStockQty`, `allowsFraction`, `updatedAt`).
3. `CachedModifiers` (`modifierGroupsJson` per product).
4. `CachedPaymentMethods` (`id`, `code`, `name`, `isCash`, `active`).
5. `CachedCustomers` (`id`, `name`, `phone`, `loyaltyPoints`, `creditLimit`, `updatedAt` — indexed on `phone` & `name`).
6. `OfflineHeldTickets` (migrates/replaces `LocalHeldTicketService`'s `SharedPreferences` JSON array, storing `localTicketId`, `serverSaleId`, `storeId`, `shiftLocalOrServerId`, `cartJson`, `updatedAt`, `status`).
7. `OfflineSales` (local receipt ledger for sales finalized offline so Cashier can view/reprint from Receipts screen before & after sync: `clientRef` PK, `offlineReceiptNo`, `serverSaleId`, `serverInvoiceNumber`, `payloadJson`, `grandTotal`, `paidAmount`, `createdAt`, `syncStatus`).
8. `SyncOutbox` (`id` autoincrement, `entityType` (`SALE`, `SHIFT_OPEN`, `SHIFT_CLOSE`, `CASH_EVENT`), `clientRef` unique, `payloadJson`, `status` (`PENDING`, `IN_FLIGHT`, `SYNCED`, `CONFLICT`), `retryCount`, `nextAttemptAt`, `lastError`, `createdAt`).
9. `OfflineSequenceCounters` (monotonically incrementing `localSeq` per store/terminal/day for `OFF-...` numbers).

#### [NEW] `bootstrap_sync_service.dart` (`frontend-flutter-pos/lib/core/sync/bootstrap_sync_service.dart`)
- Runs automatically on login, store switch, manual "Sync Catalog Now" button, and periodic background delta refresh (`updatedSince` cursor).
- Pulls active catalog, categories, modifiers, tax/store settings, payment methods, customer directory summary, and open shift state into `AppDatabase` inside a single Drift transaction (atomic swap — an interrupted sync never leaves a half-empty menu).

---

### Phase 3: Offline Authentication & PIN Lock (`frontend-flutter-pos`)

#### [NEW] `offline_pin_store.dart` (`frontend-flutter-pos/lib/core/services/offline_pin_store.dart`)
- After a successful online `AuthService.login(...)`, allow staff to set a 4–6 digit **Offline Quick PIN** (or prompt once after login if offline mode is enabled).
- Store per-user record keyed by `(userId, storeId)`:
  - `FlutterSecureStorage`: PBKDF2/SHA-256 salted PIN hash (`pinHash`, `salt`, failed PIN attempt counter + exponential lockout).
  - Signed/cached `User` roles, `permissions`, `enabledModules`, `storeIds` in `SharedPreferences` / SQLite so permissions are preserved when offline.

#### [MODIFY] [`auth_provider.dart`](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/frontend-flutter-pos/lib/core/providers/auth_provider.dart) & [`login_screen.dart`](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/frontend-flutter-pos/lib/features/auth/screens/login_screen.dart)
- On app cold start in [`AuthNotifier._initializeAuth`](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/frontend-flutter-pos/lib/core/providers/auth_provider.dart#L13-L32):
  - If online & JWT valid -> normal startup.
  - If offline (`!connected`) & cached user exists -> **do NOT auto-logout even if JWT expired**; route to **"Offline PIN Unlock"** screen (`OfflineUnlockScreen`) listing cashiers previously signed in on this terminal.
  - Entering valid PIN sets `authState = OfflineUnlockedUser` (`isOfflineSession = true`), allowing POS sales into the Outbox.
  - Also preserve explicit **Sign Out**: logging out clears the active session (if user switches cashier online, or locks screen back to PIN pad).

---

### Phase 4: Offline POS Selling, Local Pricing/Tax Parity & Printing (`frontend-flutter-pos`)

Ensure offline math, shifts, held tickets, and receipts match the online experience with zero data loss.

#### [NEW] `offline_tax_and_total_calculator.dart` (`frontend-flutter-pos/lib/features/pos/services/offline_tax_and_total_calculator.dart`)
- Port [`backend-spring-boot`'s `TaxCalculator`](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/service/TaxCalculator.java) rules identically using integer minor units (`cents` / `toStringAsFixed(2)` / Decimal/fixed-point arithmetic):
  - Support `PER_ITEM` vs `GLOBAL` tax mode, `pricesIncludeTax` (inclusive vs exclusive VAT), modifier price deltas, line discounts, and invoice discount proration.
- Write unit tests comparing Dart outputs against sample backend `TaxCalculator` fixtures so totals match within `<= 0.01` when synced.

#### [MODIFY] [`product_service.dart`](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/frontend-flutter-pos/lib/features/pos/services/product_service.dart), `customer_service.dart`, [`settings_service.dart`](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/frontend-flutter-pos/lib/features/pos/services/settings_service.dart)
- Wrap online services in **Cache-First / Network-First-With-Fallback repositories**:
  - **Catalog / Settings / Payment Methods / Customers:** Online -> fetch + update Drift cache -> return; if `NetworkUnavailableException` -> query Drift SQLite (with fast SQL `LIKE` search & exact `barcode` index lookup).

#### [MODIFY] [`held_ticket_service.dart`](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/frontend-flutter-pos/lib/features/pos/services/held_ticket_service.dart)
- Unify `LocalHeldTicketService` to persist into `AppDatabase.OfflineHeldTickets` instead of unindexed `SharedPreferences` JSON.
- Offline held tickets store `localOnly = true` and can be resumed, edited, voided, or paid locally on the same terminal even without internet.
- If a ticket was originally held online (`serverSaleId != null`) and then paid while offline, queue its update+payment with the same `serverSaleId` + `clientRef` so online held ticket closes cleanly on sync!

#### [MODIFY] [`shift_service.dart`](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/frontend-flutter-pos/lib/features/pos/services/shift_service.dart)
- Support **cached active shift** on app launch offline (so a shift opened online continues accepting offline cash sales).
- Optional Phase 4b: allow opening an **offline shift** (`localShiftRef = UUID`) when offline if no shift is open, queuing `SHIFT_OPEN` ahead of subsequent `SALE` items in `SyncOutbox` (strict FIFO ordering ensures shift opens before its sales replay).

#### [MODIFY] [`payment_screen.dart`](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/frontend-flutter-pos/lib/features/pos/screens/payment_screen.dart) & [`sale_service.dart`](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/frontend-flutter-pos/lib/features/pos/services/sale_service.dart)
- Notice currently `_submitSaleToBackend` makes **two separate calls**: `createSale` then `paySale` ([lines 1043–1083](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/frontend-flutter-pos/lib/features/pos/screens/payment_screen.dart#L1043-L1083)).
- Add an `OfflineCheckoutService` fallback when `connectivityStatusProvider` is `offline` **or** when `createSale` throws `NetworkUnavailableException`:
  1. Generate stable `clientRef` (UUID v4) and sequential `offlineReceiptNo` (`OFF-...`).
  2. Calculate subtotal/tax/grandTotal via `OfflineTaxAndTotalCalculator`.
  3. Inside one Drift DB transaction:
     - Insert into `OfflineSales` (marked `PENDING_SYNC`)
     - Enqueue atomic `SALE` payload (lines + payments + `clientCreatedAt` + `shiftClientRef`/`shiftId` + `terminalId` + `registerId` + `storeId`) into `SyncOutbox`
     - Decrement local cached stock best-effort (allowing `< 0` if oversold)
     - Mark any local held ticket as paid.
  4. Clear cart, increment waiting number if Café mode, transition `PaymentScreen` to `PaymentState.completed`, and trigger local ESC/POS thermal receipt printing (`OFF-...` header + cached business header from `CachedSettings`).

---

### Phase 5: Backend Idempotent Offline Sync Endpoint (`backend-spring-boot`)

Create a single transactional server endpoint so an offline sale (create + lines + discounts + payments + stock deduction) replays atomically and idempotently.

#### [NEW] `V223__offline_sync_audit_columns.sql` (`backend-spring-boot/src/main/resources/db/migration/V223__offline_sync_audit_columns.sql`)
- Add columns to `sales`:
  - `offline_receipt_ref VARCHAR(64) NULL` (stores `OFF-...` for audit trail)
  - `client_created_at DATETIME(6) NULL` (actual POS checkout timestamp while offline, alongside DB `created_at` sync timestamp)
  - `synced_from_offline BOOLEAN NOT NULL DEFAULT FALSE`
  - `offline_sync_warning VARCHAR(500) NULL` (records variance flags like `"OFFLINE_PRICE_DIFF: +0.50"` or `"OFFLINE_STOCK_NEGATIVE:SKU-1"`).
- Add `client_ref VARCHAR(64) UNIQUE NULL` to `shifts` (if offline `SHIFT_OPEN` queuing is enabled) so shifts can also replay idempotently.

#### [MODIFY] [`Sale.java`](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/domain/Sale.java) & [`SaleDtos.java`](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/dto/SaleDtos.java) & [`SaleService.java`](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/service/SaleService.java)
- Add `@PostMapping("/api/pos/offline-sync/sales")` (plus `/api/pos/offline-sync/bootstrap` compressed catalog/settings snapshot endpoint for fast initial sync):
  1. **Idempotency first:** Check `saleRepository.findByClientRef(req.getClientRef())`. If already synced, return the existing `SaleResponse` cleanly (`200 OK`, no duplicate sale/payment/stock deduction!).
  2. **Historical Shift Resolution:** If `shiftId` was passed and that shift is now closed (`CLOSED` / `PENDING_APPROVAL`) only because the cashier closed shift online after another sale got delayed, or map to `req.shiftClientRef` — decide clear reconciliation rule:
     - **Option 1 (Default):** Attribute to the exact `shiftId` if still `OPEN` (or re-attribute to current open shift of same store/register + append `offlineSyncWarning` note if original shift already finalized Z-report, so immutable Z-reports are **never** mutated retroactively!).
  3. **Authoritative Pricing & Stock Reconciliation:**
     - Create `Sale` + `SaleLines` + apply `payments` in **one DB transaction**.
     - **Do NOT abort** if a product stock goes negative during offline sync (`allowNegativeForOfflineSync = true`); instead deduct stock and record `StockMovement` + `offlineSyncWarning` audit log for manager review!
     - If product price changed while terminal was offline: compare `clientGrandTotal` vs server `grandTotal`. Since the customer already paid `paidAmount`:
       - If difference is within `0.00`, mark `PAID`.
       - If server price increased slightly after checkout offline, keep customer paid settlement accurate (`PAID` if paid matches `clientGrandTotal` or flag `CONFLICT` / `PRICE_MISMATCH` warning for accounting audit) rather than trapping a settled offline receipt in infinite `PENDING` loops!

---

### Phase 6: Outbox Sync Worker, Conflict UI & Offline Receipts (`frontend-flutter-pos`)

#### [NEW] `outbox_sync_worker.dart` (`frontend-flutter-pos/lib/core/sync/outbox_sync_worker.dart`)
- Singleton Riverpod-managed worker triggered by:
  - App startup (if online)
  - `connectivityStatusProvider` transition `offline -> online`
  - Every `30s` heartbeat while items remain `PENDING`
  - Manual "Sync Now" button.
- Strict FIFO serial execution (using an async lock/mutex so rapid connectivity flickers never run two workers concurrently):
  - Fetches oldest `PENDING` item -> marks `IN_FLIGHT` -> posts to `/api/pos/offline-sync/...`.
  - **2xx Success:** Stores `serverSaleId` & `serverInvoiceNumber` on `OfflineSales`, deletes/marks `SYNCED` in `SyncOutbox`.
  - **401 Unauthorized / Expired JWT:** Stops worker immediately (keeps item `PENDING`), flips `reauthRequiredForSyncProvider = true` so a non-destructive banner prompts cashier to refresh login without wiping queued sales!
  - **4xx Permanent Conflict (e.g. deleted product / invalid store):** Marks item `CONFLICT` with error reason and moves on so later valid sales are **not** head-of-line blocked.
  - **5xx / Network error:** Increments `retryCount` with exponential backoff (`5s, 15s, 60s, 5m...`).

#### [NEW] `offline_sync_screen.dart` (`frontend-flutter-pos/lib/features/pos/screens/offline_sync_screen.dart`)
- Accessible from Status Bar chip & Settings/Drawer:
  - Summary cards: Pending Sales count + total offline cash/card amount, Last Catalog Sync timestamp, Conflict count.
  - List of `OfflineSales` with statuses (`Pending`, `Synced -> INV-...`, `Conflict`), "Sync Now", "Refresh Catalog Cache", "Reprint Offline Receipt", and (for managers) "Retry" or "Export Conflict JSON" emergency recovery so data can never be stranded.

---

## Verification Plan

### Automated Tests

1. **Flutter Unit & Widget Tests (`frontend-flutter-pos`):**
   ```bash
   cd MenaLeabTest/frontend-flutter-pos
   flutter test
   ```
   Add test suites covering:
   - `offline_tax_and_total_calculator_test.dart`: verifies `PER_ITEM`, `GLOBAL`, inclusive VAT, line discounts, and invoice discount math match `backend-spring-boot`'s `TaxCalculator` across multi-currency USD/KHR cases.
   - `app_database_test.dart` (in-memory SQLite via `NativeDatabase.memory()`): verifies catalog upsert/search/barcode lookup, atomic `OfflineSales` + `SyncOutbox` enqueue, and sequence counter persistence.
   - `outbox_sync_worker_test.dart`: verifies FIFO ordering, `401` pause-without-data-loss, `4xx` conflict isolation (does not block subsequent valid sales), `5xx` exponential backoff, and idempotent retry handling.
   - `offline_pin_store_test.dart`: verifies PBKDF2/SHA-256 PIN verification, lockout after 5 bad attempts, and cold-start offline unlock without network.

2. **Backend Unit & Integration Tests (`backend-spring-boot`):**
   ```bash
   cd MenaLeabTest/backend-spring-boot
   mvn -Dtest=OfflineSyncServiceTest,OfflineSyncControllerIntegrationTest test
   ```
   Verify:
   - Replay with identical `clientRef` twice produces **1** `Sale`, **1** set of `Payment` rows, and **1** stock deduction.
   - Replay when product stock is `0` succeeds with negative stock + `offlineSyncWarning` audit note (no silent rollback/loss of paid sale).
   - Replay when original shift already finalized Z-report does not mutate the closed Z-report and logs clear re-attribution warning.
   - Flyway `V223` validates cleanly (`TestGuardInventoryTest` + migration verification).

### Manual Verification

1. **Cold-Start & Sell Completely Offline:**
   - Sign in online -> trigger catalog bootstrap sync -> set 4-digit Offline PIN.
   - Disable Wi-Fi/network (or point to unreachable host), close app completely, relaunch app -> unlock with Offline PIN.
   - Scan barcode, add modifiers & discount, pay Cash, verify `OFF-...` thermal receipt prints and local Waiting Ticket appears.
2. **Reconnect & Idempotent Sync:**
   - Re-enable network -> verify Status Bar transitions `Offline` -> `Syncing` -> `Online`.
   - Confirm queued sale gets real `INV-...` on backend, shows `SYNCED` in Sync Inspector & Receipts list, and appears in Admin Web / Mobile reports with correct `clientCreatedAt`.
3. **Expired JWT Offline -> Online Recovery:**
   - Expire token while offline, create 2 offline sales, reconnect -> verify sync pauses cleanly with re-auth prompt (no lost sales), re-login -> verify both sales immediately drain and sync once.
