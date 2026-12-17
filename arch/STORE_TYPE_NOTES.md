# Store Type Implementation Notes (`RESTAURANT` | `CAFE` | `MINIMART`)

This note tracks our step-by-step implementation of **Store Types** across the connected `MenaLeabTest` suite so one central backend (`backend-spring-boot`) can serve **Restaurants**, **Cafés**, and **Minimarts** cleanly.

---

## How the Connected Apps Share Store Type

All apps in `MenaLeabTest` connect to `backend-spring-boot` (`:8081`). Adding `storeType` and `features` on `Store` is **100% backward-compatible** (existing stores default to `RESTAURANT`; apps that don't read the new fields yet continue working without breaking):

| App in `MenaLeabTest` | How It Uses `storeType` / `features` |
|---|---|
| `backend-spring-boot` | Source of truth: stores `store_type` in MySQL, computes `features` via `StoreFeaturePolicy`, returns both in `/api/stores` and `/api/users/me/stores`. |
| `frontend-flutter-pos` | Adapts drawer navigation & POS Register (Minimart = barcode-first; Café = modifiers + waiting number; Restaurant = tables + open tickets + KDS). |
| `admin_panel_flutter_web` | Lets Top Management pick `RESTAURANT`, `CAFE`, or `MINIMART` when creating/editing a store, and hides irrelevant menus per store. |
| `frontend_flutter_displayscreen_kitchen` | Enabled when `features.kitchenDisplay == true` (`RESTAURANT`, `CAFE`). |
| `frontend_flutter_waiter_order` | Enabled when `features.waiterApp == true` (`RESTAURANT`). |
| `frontend_flutter_qr_menu` | Enabled when `features.qrMenu == true` (`RESTAURANT`, `CAFE`). |
| `frontend_flutter_barcode_scanner` | Primary flow for `MINIMART` (`features.barcodeFirst == true`), optional for others. |
| `frontend_flutter_customer_screen` / `mobile_app` | Works across all 3 store types. |

---

## Feature Matrix by Store Type

| Feature Flag | `RESTAURANT` | `CAFE` | `MINIMART` |
|---|:---:|:---:|:---:|
| `diningTables` | `true` | `false` | `false` |
| `kitchenDisplay` | `true` | `true` | `false` |
| `waiterApp` | `true` | `false` | `false` |
| `qrMenu` | `true` | `true` | `false` |
| `modifiers` | `true` | `true` | `false` |
| `waitingNumber` | `false` | `true` | `false` |
| `openTickets` | `true` | `true` | `false` |
| `barcodeFirst` | `false` | `false` | `true` |

---

## Step-by-Step Progress

### Step 1 — Backend Foundation & APIs (DONE & TESTED)
- **Migration**: [V209__add_store_type.sql](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/backend-spring-boot/src/main/resources/db/migration/V209__add_store_type.sql) — adds `store_type VARCHAR(20) NOT NULL DEFAULT 'RESTAURANT'` to `stores`.
- **Domain & Policy**:
  - [StoreType.java](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/domain/StoreType.java) — `RESTAURANT`, `CAFE`, `MINIMART` + safe parser.
  - [StoreFeaturePolicy.java](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/service/StoreFeaturePolicy.java) — resolves `StoreFeatures` per `StoreType`.
  - [Store.java](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/domain/Store.java) — added `storeType` column.
- **APIs Updated**:
  - `GET/POST/PUT /api/stores` ([StoreDtos.java](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/dto/StoreDtos.java), [StoreService.java](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/service/StoreService.java)) — accepts `storeType` and returns `storeType` + `features`.
  - `GET /api/users/me/stores` ([UserStoreDtos.java](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/dto/UserStoreDtos.java), [UserStoreService.java](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/service/UserStoreService.java)) — returns `storeType` + `features` for every permitted store.
- **Tests Verified**:
  - [StoreFeaturePolicyAndServiceTest.java](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/service/StoreFeaturePolicyAndServiceTest.java) + `StoreScopeGuardTest` — **23/23 passed**.

---

### Step 2 — Frontend Models, Store Selector & Drawer/Route Gating (DONE & TESTED)
- **Models & Features**:
  - [store_type.dart](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/frontend-flutter-pos/lib/core/models/store_type.dart) — `StoreType` (`restaurant`, `cafe`, `minimart`) + `StoreFeatures` (`allowsRoute(...)`).
  - [permitted_store.dart](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/frontend-flutter-pos/lib/core/models/permitted_store.dart) — parses `storeType` & `features` backward-compatibly.
- **Active Store Context**:
  - [store_context_provider.dart](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/frontend-flutter-pos/lib/core/providers/store_context_provider.dart) — added `activeStoreProvider` and `activeStoreFeaturesProvider`.
- **Store Admin UI & Service**:
  - [store_admin_service.dart](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/frontend-flutter-pos/lib/core/services/store_admin_service.dart) — `StoreRecord.storeType` + sends `storeType` on create/update.
  - [stores_registers_screen.dart](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/frontend-flutter-pos/lib/features/pos/screens/stores_registers_screen.dart) — added `Store Type` dropdown (`Restaurant`, `Café`, `Minimart`) to Add/Edit Store dialogs and a type badge on each store card.
- **Drawer Gating**:
  - [_pos_drawer.dart](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/frontend-flutter-pos/lib/features/pos/screens/_pos_drawer.dart) — hides Dining Tables, Reservations, Open Tickets, Modifiers, and Sales-by-Modifier routes when disabled by the active store's type.
- **Tests Verified**:
  - [store_type_features_test.dart](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/frontend-flutter-pos/test/store_type_features_test.dart) + `stores_registers_screen_test.dart` + `drawer_permissions_test.dart` + `app_landing_test.dart` — **100/100 passed**.

---

### Step 3 — POS Register Adaptation & RouteGuard Enforcement (DONE & TESTED)
- **Route Guard Enforcement**:
  - [route_guard.dart](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/frontend-flutter-pos/lib/features/home/widgets/route_guard.dart) — checks `activeStoreFeaturesProvider.allowsRoute(route)` in addition to `RouteAccess.canOpen(user, route)`, blocking direct navigation to disabled modules (e.g., `/tables` on Minimart or Café).
- **POS Cart & Checkout Adaptation**:
  - [cart_panel.dart](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/frontend-flutter-pos/lib/features/pos/widgets/cart_panel.dart) — hides the Table chip on `CAFE` and `MINIMART`, and hides the Dine-In/Takeaway Order Mode chip on `MINIMART`.
  - [cart_totals.dart](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/frontend-flutter-pos/lib/features/pos/widgets/cart_totals.dart) — hides the Hold Ticket button on `MINIMART` for a cleaner fast-checkout layout.
- **Tests Verified**:
  - [store_type_features_test.dart](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/frontend-flutter-pos/test/store_type_features_test.dart) (including `RouteGuard` widget tests for Restaurant, Café, and Minimart) + `app_landing_test.dart` + `stores_registers_screen_test.dart` + `drawer_permissions_test.dart` — **101/101 passed**.

---

### Phase 2B — Secure Token Storage & Admin Panel `storeType` (DONE & TESTED)
- **`frontend-flutter-pos` Secure JWT Storage**:
  - [auth_token_store.dart](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/frontend-flutter-pos/lib/core/services/auth_token_store.dart) — stores bearer JWT in `FlutterSecureStorage` with an in-memory cache and automatic one-time migration out of legacy plaintext `SharedPreferences`.
  - Wired into [auth_service.dart](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/frontend-flutter-pos/lib/core/services/auth_service.dart) and [api_service.dart](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/frontend-flutter-pos/lib/core/services/api_service.dart).
  - Verified with [auth_token_store_test.dart](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/frontend-flutter-pos/test/auth_token_store_test.dart) (**3/3 passed**) + `session_and_permission_sync_test.dart`.
- **`admin_panel_flutter_web` Store Type**:
  - Updated `StoreRef` in [store_scope.dart](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/admin_panel_flutter_web/lib/core/stores/store_scope.dart) and [access_api.dart](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/admin_panel_flutter_web/lib/features/access/access_api.dart) to carry `storeType` + `storeTypeLabel`.
  - Entire `admin_panel_flutter_web` test suite passed (**145/145**).

---

### Step 4 — Backend `403 FEATURE_DISABLED` Enforcement (DONE & TESTED)
- [FeatureDisabledException.java](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/exception/FeatureDisabledException.java) & [GlobalExceptionHandler.java](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/exception/GlobalExceptionHandler.java) — maps disabled store-type feature attempts to HTTP `403` with `code: "FEATURE_DISABLED"`.
- [StoreFeaturePolicy.java](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/service/StoreFeaturePolicy.java) & [TableService.java](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/service/TableService.java) — `requireDiningTables(store)` blocks table create/update/delete/mutation calls on `CAFE` and `MINIMART` stores.
- Verified with [StoreFeaturePolicyAndServiceTest.java](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/service/StoreFeaturePolicyAndServiceTest.java) + `StoreScopeGuardTest` (**24/24 passed**).

---

### Optional Next Steps
- Propagate `storeType` / `features` checks into companion apps (`kitchen`, `waiter`, `qr_menu`).
- Phase 3 performance: switch `User.roles` / `Role.permissions` to `FetchType.LAZY` and replace `findAll()` + in-memory store filtering with SQL queries.
