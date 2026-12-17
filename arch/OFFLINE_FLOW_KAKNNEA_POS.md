# KAKNNEA POS — Project-Specific Offline Flow & Design

This document maps offline-first architecture **specifically onto the `MenaLeabTest` codebase** ([`frontend-flutter-pos`](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/frontend-flutter-pos), [`pos_core_commons`](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/packages/pos_core_commons), and [`backend-spring-boot`](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/backend-spring-boot)), documenting what already exists, the exact offline runtime flows for KAKNNEA POS, how it protects your existing financial/security controls, and how to walk through it in an interview.

---

## 1. Where KAKNNEA POS Stands Today (Verified Codebase Baseline)

| Layer | What Already Exists in Repo | What Must Be Added / Upgraded |
| --- | --- | --- |
| **App Scope** | [`frontend-flutter-pos`](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/frontend-flutter-pos) (Desktop/Tablet POS) + shared identity helpers in [`pos_core_commons`](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/packages/pos_core_commons). | Make `frontend-flutter-pos` offline-capable; keep Waiter/KDS/Admin Web online-first (or expand later via shared patterns). |
| **Network & Switches** | [`app_config.dart`](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/frontend-flutter-pos/lib/core/config/app_config.dart#L11-L65) uses static switches (`enableHeldTicketSync`, `useApiCartService`, `useApiTableService`); [`status_bar.dart`](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/frontend-flutter-pos/lib/features/pos/widgets/status_bar.dart#L12-L22) has an unwired `online = true` display flag; `connectivity_plus` is declared in `pubspec.yaml`. | Wire live `connectivityStatusProvider` (`connectivity_plus` + `/actuator/health` probe) and [`api_service.dart`](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/frontend-flutter-pos/lib/core/services/api_service.dart) `NetworkUnavailableException` so routing switches automatically at runtime instead of static booleans. |
| **Local Storage** | `SharedPreferences` (`CartState`, [`LocalHeldTicketService`](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/frontend-flutter-pos/lib/features/pos/services/held_ticket_service.dart#L67-L151), store theme, terminal ID) + `FlutterSecureStorage` ([`auth_token_store.dart`](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/frontend-flutter-pos/lib/core/services/auth_token_store.dart), `DeviceSecretStore`). | Add **Drift (SQLite)** `AppDatabase` for catalog, modifiers, tax/store settings, payment methods, customers, local held tickets, `OfflineSales`, and `SyncOutbox`. |
| **Auth & Security** | [`AuthNotifier._initializeAuth`](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/frontend-flutter-pos/lib/core/providers/auth_provider.dart#L13-L32) clears session if `isJwtExpired(token)` is true; [`application.yml`](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/backend-spring-boot/src/main/resources/application.yml#L75-L88) sets 12h JWT (`access-token-minutes: 720`) + `require-terminal-id: true` + flexible device policies (`requireDevicePlacement`, `requireDeviceSecret`). | Add `OfflinePinStore` (salted PIN hash in `FlutterSecureStorage`) so signed-in staff can unlock offline without wiping cached permissions or pending sales when the 12h JWT expires offline. |
| **Checkout & Idempotency** | [`PaymentScreen._submitSaleToBackend`](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/frontend-flutter-pos/lib/features/pos/screens/payment_screen.dart#L1043-L1083) calls `createSale` then `paySale`; backend [`SaleService.create`](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/service/SaleService.java#L172-L182) & `pay` already deduplicate via `clientRef` / `Idempotency-Key`. | Add `OfflineCheckoutService`, `OfflineTaxAndTotalCalculator` matching [`TaxCalculator.java`](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/util/TaxCalculator.java), thermal `OFF-...` receipts, atomic `POST /api/pos/offline-sync/sales`, and Flyway `V223`. |

---

## 2. KAKNNEA POS Offline Flow (Step by Step)

```mermaid
sequenceDiagram
    actor Cashier
    participant POS as frontend-flutter-pos
    participant Auth as AuthNotifier + OfflinePinStore
    participant DB as Drift SQLite (Cache + Outbox)
    participant Print as Thermal Printer (ESC/POS)
    participant API as backend-spring-boot

    Note over POS,API: STEP A — Online Login & Warm Cache
    Cashier->>POS: Online Login (email/password + TerminalId + DeviceSecret)
    POS->>API: POST /api/auth/login
    API-->>POS: JWT + User + Permissions + Security Policy
    POS->>Auth: Prompt/Save 4-6 digit Offline PIN (SecureStorage)
    POS->>API: GET /api/pos/offline-sync/bootstrap
    POS->>DB: Atomic Swap (Products, Barcodes, Tax, Settings, Customers, PaymentMethods)

    Note over POS,DB: STEP B — Internet Drops (Cold Start or Mid-Shift)
    Cashier->>POS: Unlock POS with Offline PIN
    Auth->>Auth: Verify salted PIN hash locally (even if JWT expired)
    Cashier->>POS: Scan Barcodes, Apply Modifiers/Discount, Take Cash / Static QR
    POS->>DB: Compute Tax/Total locally -> Atomic Tx:\nSave OfflineSales (OFF-...) + Append SyncOutbox (clientRef UUID)
    POS->>Print: Print Thermal Receipt (OFF-T1A2-20261216-0001)

    Note over POS,API: STEP C — Internet Returns (Auto-Reconcile)
    POS->>API: GET /actuator/health -> 200 OK
    loop FIFO per SyncOutbox row
        POS->>API: POST /api/pos/offline-sync/sales (clientRef, clientCreatedAt, lines, payments)
        API->>API: Check findByClientRef(clientRef) (Idempotent!)\nApply stock (allow negative + warning) + Assign INV-...
        API-->>POS: 200 OK { saleId, invoiceNumber, warning }
        POS->>DB: Update OfflineSales -> SYNCED + Mark SyncOutbox SYNCED
    end
```

### Detailed Walkthrough of Each KAKNNEA Flow

#### Flow 1: Startup & Offline PIN Unlock ([`AuthNotifier`](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/frontend-flutter-pos/lib/core/providers/auth_provider.dart))
1. **Online startup + valid JWT:** Works exactly as today (`_initializeAuth` loads user, refreshes permissions via `/api/auth/me`, refreshes Drift catalog cache).
2. **Offline startup:** Instead of calling `await _authService.logout()` when `isJwtExpired(token)` is true:
   - Check `connectivityStatusProvider` and `OfflinePinStore.hasCachedProfile()`.
   - If offline and a cached cashier profile + PIN exists, transition to **`OfflineUnlockScreen`** (keypad).
   - Cashier enters 4–6 digit PIN -> verified against salted hash in `FlutterSecureStorage` -> app opens using cached `User.roles`, `User.permissions`, `User.enabledModules`, and `activeStoreId`.
   - **Device Termination Protection:** When connectivity returns, [`DeviceContextFilter`](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/security/DeviceContextFilter.java) still enforces `DEVICE_TERMINATED` (if an admin revoked the device remotely while it was offline, sync stops and notifies the terminal).

#### Flow 2: Online Catalog & Settings Sync -> Offline Read Fallback
1. [`product_service.dart`](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/frontend-flutter-pos/lib/features/pos/services/product_service.dart), [`settings_service.dart`](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/frontend-flutter-pos/lib/features/pos/services/settings_service.dart), `customer_service.dart`, and [`sale_service.dart`](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/frontend-flutter-pos/lib/features/pos/services/sale_service.dart) (`getPaymentMethods()`) cache successful online fetches into Drift (`CachedProducts`, `CachedCategories`, `CachedModifiers`, `CachedSettings`, `CachedPaymentMethods`, `CachedCustomers`).
2. When offline (or when `NetworkUnavailableException` is thrown), reads transparently query Drift SQLite:
   - Barcode scanner queries exact indexed `CachedProducts.barcode`.
   - Tax rules read `CachedSettings` (`taxMode`: `PER_ITEM` vs `GLOBAL`, `pricesIncludeTax`, `globalTaxRate`, `khrUsdRate`).

#### Flow 3: Held Tickets While Offline ([`held_ticket_service.dart`](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/frontend-flutter-pos/lib/features/pos/services/held_ticket_service.dart))
- Today [`AppConfig.enableHeldTicketSync`](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/frontend-flutter-pos/lib/core/config/app_config.dart#L40) is a static boolean (`true`).
- With offline support:
  - **Online:** Uses `ApiHeldTicketService` (`/api/pos/open-tickets`) normally.
  - **Offline:** Falls back to Drift-backed `OfflineHeldTickets` on that terminal (`localOnly = true`) so cashiers can still hold walk-in/takeaway orders locally and resume/pay them on the same terminal without hitting `SharedPreferences` size limits.

#### Flow 4: Offline Checkout, Calculation Parity & Printing ([`payment_screen.dart`](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/frontend-flutter-pos/lib/features/pos/screens/payment_screen.dart))
- **Online:** `PaymentScreen` keeps calling `createSale` + `paySale` live (so server authoritative pricing, loyalty redemption, and instant `INV-...` numbers stay unchanged).
- **Offline (or `NetworkUnavailableException` during `createSale`):**
  1. `OfflineTaxAndTotalCalculator` computes line totals, modifiers, discounts, and `TaxCalculator`-parity VAT (`PER_ITEM` / `GLOBAL` / tax-inclusive).
  2. In **one SQLite transaction**:
     - Increments `OfflineSequenceCounters` -> generates `OFF-{terminalShort}-{YYYYMMDD}-{seq}`.
     - Inserts display receipt into `OfflineSales` (visible in Receipts screen + reprintable).
     - Enqueues atomic `SALE` payload (`clientRef` UUID, `clientCreatedAt`, `offlineReceiptNumber`, `storeId`, `shiftId` or `shiftClientRef`, lines, payments) into `SyncOutbox`.
     - Decrements `CachedProducts.cachedStockQty` locally (warning only, does not block).
  3. Clears cart, saves Café waiting ticket if active, transitions UI to `PaymentState.completed`, and prints ESC/POS thermal receipt with `OFF-...` reference + cached store header.

#### Flow 5: Reconnect & Backend Reconciliation (`backend-spring-boot`)
- `OutboxSyncWorker` listens to `connectivityStatusProvider` and drains `SyncOutbox` in strict FIFO order to `POST /api/pos/offline-sync/sales`:
  1. **Deduplication:** Backend checks `saleRepository.findByClientRef(req.clientRef)`. Already synced -> returns `200 OK` with existing `SaleResponse`.
  2. **Audit Metadata (`V223`):** Persists `offline_receipt_ref`, `client_created_at`, `synced_from_offline = true`, and `offline_sync_warning`.
  3. **Shift Attribution:** Attributes to the `shiftId` if still `OPEN`; if that shift already finalized its Z-report while offline, re-attributes to the active open shift of the same store/register with a warning note so finalized Z-reports remain immutable.
  4. **Permissive Stock Reconciliation:** Deducts stock even if quantity drops below `0`, creating `StockMovement` + flagging `OFFLINE_STOCK_NEGATIVE` in `offline_sync_warning` for store manager review.

---

## 3. Feature Availability Matrix in KAKNNEA POS

| POS Feature | Online | Offline | Notes |
| --- | --- | --- | --- |
| Product grid & Barcode scan | Yes | Yes | From Drift SQLite cache |
| Modifiers, Line & Invoice Discounts | Yes | Yes | Computed locally matching `TaxCalculator.java` |
| Walk-in / Takeaway Cash & Card/Static QR | Yes | Yes | Queued atomically in `SyncOutbox` |
| Thermal ESC/POS Printing & Cash Drawer | Yes | Yes | Local USB / LAN / Bluetooth / Windows spooler |
| Same-Terminal Hold & Resume Ticket | Yes | Yes | Stored in Drift `OfflineHeldTickets` |
| Single-Store Mode & Shift Attribution | Yes | Yes | Uses cached store & open shift (or offline shift) |
| Cross-Device Table Status / KDS / Waiter Sync | Yes | **Paused** | Requires shared real-time WebSocket state |
| Dynamic Online Bank QR Verification | Yes | **Paused** | Cashier uses manual/static QR confirmation offline |
| Loyalty Point Redemption / Gift Cards | Yes | **Paused** | Requires live balance check; earn can sync later |
| Remote Manager Approval Tokens | Yes | **Paused** | Local override or requires online manager login |

---

## 4. How KAKNNEA POS Protects Against Errors

1. **Protecting Online Mode:** Online flows (`ApiHeldTicketService`, `createSale` + `paySale`, KDS, WebSockets) are untouched whenever `connectivityStatusProvider` is `online`.
2. **Protecting Payments & Stock Integrity:** Using the existing `clientRef` unique constraint on `sales` guarantees network drops mid-sync never create duplicate revenue or double stock deductions; permissive offline stock replay ensures no paid customer cash disappears if stock hit 0 elsewhere.
3. **Protecting Immutable Financial Reports:** Delayed offline sales never alter already-closed Z-reports (`ShiftStatus.CLOSED`); variances are explicitly stamped into `offline_sync_warning` + `AuditService`.
4. **Protecting Security & Access Controls:**
   - Offline PINs are salted & hashed in `FlutterSecureStorage` with retry lockout (no plaintext PINs).
   - Sync still requires a valid non-revoked JWT + device identity (`TerminalIdService`, `DeviceSecretStore`); an expired token **pauses** sync cleanly without deleting queued sales until the user re-authenticates.
   - Single-flight mutex in `OutboxSyncWorker` prevents double-submission when Wi-Fi flickers.

---

## 5. How to Describe This in Your Interview (Project Walkthrough Script)

> *"In KAKNNEA POS (Flutter + Spring Boot), I designed offline support as an **Online-First with Automatic Offline Fallback** pipeline so real-time restaurant features (tables, KDS, live KHQR, instant invoice numbering) continue running normally whenever internet is available.*
> *When the health probe detects an outage, cashiers unlock the terminal via a salted **Offline PIN** stored in secure storage, browse an indexed **Drift (SQLite)** catalog cache, compute VAT and discounts locally with **fixed-point parity** matching the Java `TaxCalculator`, issue clearly marked **`OFF-...` thermal receipts**, and persist both the sale and a **`SyncOutbox`** record inside a single SQLite transaction.*
> *Upon reconnect, a **single-flight FIFO worker** replays transactions to an idempotent Spring Boot endpoint deduplicated by **`clientRef` UUID**. If stock went to zero on another terminal while offline, the backend records the paid sale with a flagged stock-variance audit warning rather than dropping revenue, never mutates finalized Z-reports, and pauses safely without losing queued data if a 12-hour JWT expired."*

### Recap Summary
- **Baseline:** Codebase already has `connectivity_plus`, `CartState`, `LocalHeldTicketService`, `clientRef` idempotency on `Sale`, and `FlutterSecureStorage`; missing pieces are Drift SQLite, live reachability probe, Offline PIN unlock, local tax parity, FIFO outbox worker, and `V223` batch sync endpoint.
- **KAKNNEA Flow:** Warm cache online -> PIN unlock + Drift reads + atomic `OfflineSales`/`SyncOutbox` + `OFF-...` print offline -> FIFO `clientRef` sync + `INV-...` reconciliation + variance warnings online.
- **Safety Guarantees:** Online mode stays 100% intact; `401` pauses safely; `4xx` conflicts don't block valid sales; Z-reports remain immutable; no duplicate payments or lost cash sales.
