# KAKNNEA POS — Technical Architecture & Implementation Dossier (`MenaLeabTest/`)

> **Purpose:** Fact-grounded system dossier for an AI interview coach conducting a Flutter Developer technical interview on the KAKNNEA POS monorepo (`MenaLeabTest/`). Every dependency, file path, symbol, protocol, and test count below is extracted directly from source.

---

## 1. Repository & Tech Stack Map

### 1.1 SDKs & Core Dependencies (Flutter / Dart)
- **Installed/Locked SDKs** (`frontend-flutter-pos/pubspec.lock`): `dart >=3.10.0 <4.0.0`, `flutter >=3.38.0`. (`frontend-flutter-pos` and `pos_core_commons` declare `sdk: '>=3.0.0 <4.0.0'`; the other 7 apps declare `sdk: ^3.11.1`).
- **State Management:** `flutter_riverpod: ^2.4.9` across 7 apps; `^2.6.1` in `frontend_flutter_qr_menu`. Uses `StateNotifierProvider`, `StateProvider`, `FutureProvider`, and `Provider` (Riverpod 2.x manual providers, no `riverpod_generator`).
- **HTTP Client:** `dio: ^5.3.3` (`ApiService` wrapper in staff/QR/admin apps; `frontend_flutter_customer_screen` and `frontend_flutter_barcode_scanner` are pure WebSocket/UI clients with no `dio`).
- **WebSockets:** `web_socket_channel: ^3.0.3` (raw `WebSocketChannel.connect` against Spring `WebSocketHandler`, **not** STOMP/SockJS).
- **Routing:**
  - `frontend_flutter_qr_menu`: `go_router: ^14.6.2` + `flutter_web_plugins` (`usePathUrlStrategy()` so `/table/:token` QR URLs don't 404).
  - `frontend-flutter-pos` & other staff apps: Imperative `Navigator` + `app_routes.dart` + `RouteGuard` (`ConsumerWidget`) + `appNavigatorKey`.
- **Persistence & Secure Storage:**
  - `shared_preferences: ^2.2.2` (`^2.5.3` in `frontend_flutter_qr_menu`) for cached user JSON, cart state, locale, and `terminal_id`.
  - `flutter_secure_storage: ^10.0.0` (Windows Credential Manager / Android Keystore / iOS Keychain) for enrolled POS device secret (`X-Device-Secret`) and auth token (`AuthTokenStore`).
- **Printing & PDF:**
  - Large-format / driver PDFs: `pdf: ^3.10.4`, `printing: ^5.12.0`.
  - Direct ESC/POS thermal: `esc_pos_utils_plus: ^2.0.4`, `print_bluetooth_thermal: ^1.2.1`, `flutter_pos_printer_platform_image_3: ^1.2.4`, `image: ^4.3.0`, plus `win32: ^5.13.0` + `ffi: ^2.1.0` in `frontend-flutter-pos` for raw Windows spooler printing.
- **Localization & Codegen:** `flutter_localizations`, `intl: ^0.20.2`, `generate: true` (`flutter gen-l10n` + ARB files), `equatable: ^2.0.5`, `uuid: ^4.2.1`, `json_serializable: ^6.7.1` + `build_runner: ^2.4.7` (in POS & Mobile), `mockito: ^5.4.4`.
- **Hardware / Media:** `mobile_scanner: ^7.4.0`, `connectivity_plus: ^5.0.2`, `fl_chart: ^1.2.0`, `audioplayers: ^6.7.1`, `skeletonizer: ^2.1.3`, `permission_handler: ^11.2.0`.

### 1.2 Backend Stack (`backend-spring-boot/pom.xml` & `application.yml`)
- **Framework & Runtime:** Spring Boot `3.5.16`, Java `25`, Lombok `1.18.42`, MapStruct `1.5.5.Final`.
- **Database & Migrations:** MySQL (`mysql-connector-j`, HikariCP pool max `20`, `open-in-view: false`, `ddl-auto: none`, UTC JDBC timezone) + **Flyway** (`210` SQL migrations in `src/main/resources/db/migration/`). In production (`FLYWAY_MIGRATE_ON_STARTUP=false`), the app only validates and refuses to start on pending/altered migrations; out-of-band migrations run via `com.kaknnea.pos.tools.MigrateMain`.
- **Auth & Security:** Spring Security + `jjwt` `0.11.5` (HS256+ secret >= 32 bytes via `JWT_SECRET`, `access-token-minutes: 720`, issuer `kaknnea-pos`), in-memory rate limiting via `Caffeine` (`RateLimitFilter`), Springdoc OpenAPI `2.8.17` (disabled by default via `SWAGGER_ENABLED:false`).
- **Server-Side PDF / QR:** `openhtmltopdf-pdfbox: 1.0.10`, `com.google.zxing` `3.5.3`, `spring-boot-starter-websocket`, `spring-boot-starter-mail`.

### 1.3 Monorepo Structure (`MenaLeabTest/`)
| Package / App | Responsibility | Key Dependencies |
| :--- | :--- | :--- |
| `packages/pos_core_commons` | Shared staff-app primitives: `TerminalIdStore`, `isJwtExpired`, `FeatureGate` / `ModuleKeys`, `StoreScopeRules`, `ClientAppIdentity`, `DeviceSecretHeader`, `PagedResult`, `PermissionNames`, `DialogHeader`. | `flutter`, `shared_preferences` |
| `frontend-flutter-pos` | Primary Desktop/Tablet/Web POS terminal: catalog, cart, split/multi-currency payment (USD/KHR), held tickets, shifts (X/Z reports), inventory, purchasing, reports, thermal/PDF printing, customer display & scanner host. | `pos_core_commons`, `flutter_riverpod`, `dio`, `flutter_secure_storage`, `win32`/`ffi`, `esc_pos_utils_plus`, `pdf`/`printing`, `web_socket_channel` |
| `frontend_flutter_mobile_app` | Mobile POS & manager companion app (Android/iOS): sales, inventory, discounts/rewards, Bluetooth/Wi-Fi ESC/POS & A4 PDF printing. | `pos_core_commons`, `flutter_riverpod`, `dio`, `flutter_secure_storage`, `esc_pos_utils_plus`, `pdf`/`printing`, `web_socket_channel` |
| `frontend_flutter_displayscreen_kitchen` | Kitchen Display Screen (KDS): 3-column/tabbed ticket board (`WAITING`, `COOKING`, `FINISHED`) driven by `/ws/qr-orders`, plus Khmer-safe kitchen ticket thermal/PDF printing. | `pos_core_commons`, `flutter_riverpod`, `dio`, `web_socket_channel`, `esc_pos_utils_plus`, `pdf`/`printing`, `image` |
| `frontend_flutter_waiter_order` | Floor-staff Waiter app: table selection, dine-in ordering, and real-time kitchen ticket status tracking via `/ws/qr-orders`. | `pos_core_commons`, `flutter_riverpod`, `dio`, `flutter_secure_storage`, `web_socket_channel` |
| `frontend_flutter_customer_screen` | Customer-facing secondary display: pairs via QR/code (`mobile_scanner`) and renders live cart/totals/QR payment over `/ws/customer-display`. | `flutter_riverpod`, `web_socket_channel`, `mobile_scanner`, `shared_preferences` |
| `frontend_flutter_qr_menu` | Customer self-ordering web app: opened via `/table/:token` (`go_router` path URLs), public `/api/public/qr/**`, `uuid` `roundId` idempotency, live `/ws/catalog` refresh. | `flutter_riverpod`, `dio`, `go_router`, `uuid`, `web_socket_channel`, `flutter_web_plugins` |
| `frontend_flutter_barcode_scanner` | Phone companion barcode scanner: scans via `mobile_scanner` and relays barcodes to POS over `/ws/scanner`. | `flutter_riverpod`, `mobile_scanner`, `web_socket_channel`, `shared_preferences` |
| `admin_panel_flutter_web` | Back-office Flutter Web admin panel (replaced retired Angular panel; `X-Client: web` exempts it from `TERMINAL_ID_REQUIRED`). | `pos_core_commons`, `flutter_riverpod`, `dio`, `shared_preferences` |
| `backend-spring-boot` | Monolithic Spring Boot REST + WebSocket backend serving all 8 Flutter clients. | Spring Boot 3.5.16, MySQL, Flyway, JWT, Caffeine |

---

## 2. Flutter Architecture & Code Patterns

### 2.1 State Management (Riverpod 2.x)
All 8 Flutter apps use `flutter_riverpod` with `StateNotifierProvider` / `StateNotifier` + `ProviderScope` at root.

1. **Auth Lifecycle (`frontend-flutter-pos/lib/core/providers/auth_provider.dart`):**
   - `AuthNotifier extends StateNotifier<AsyncValue<User?>>` initializes in constructor via `_initializeAuth()`: reads token from `AuthTokenStore`, validates locally with `isJwtExpired(token)` from `pos_core_commons` (fail-safe: malformed/missing `exp` returns `true` -> logs out), then fetches `User` via `AuthService.getCurrentUser()`.
   - `login()` sets `AsyncValue.loading()`, awaits `authService.login(...)`, sets `AsyncValue.data(user)`, and on error sets `AsyncValue.error(...)` **and `rethrow`s** (explicitly documented bug fix: swallowing the exception previously caused `Navigator.pushReplacementNamed('/pos')` in `login_screen.dart` to navigate to `PosScreen` even on failed login).
   - Convenience derived providers (`currentUserProvider`, `isAuthenticatedProvider`, `isLoadingProvider`) watch `authProvider` so widgets rebuild reactively.
2. **POS Cart & Order State (`frontend-flutter-pos/lib/features/pos/providers/cart_provider.dart`):**
   - `CartState` is an immutable/serializable state object (`toJson` / `fromJson` persisted to `SharedPreferences` for crash/offline survival) holding `items`, `discount`, `discountType`, `loyalty`, `orderMode` (`dineIn`, `takeaway`, `delivery`), `tableId`, `waitingNumber`, `heldTicketId`, and `redeemedRewardId`.
   - `PosScreen` (`features/pos/screens/pos_screen.dart`) watches `cartProvider` via `ref.watch(cartProvider)` to update the right-hand `CartPanel` (wide) or bottom summary bar (narrow).

### 2.2 Networking, Auth, Idempotency & Real-Time Layer
- **REST & Interceptors (`frontend-flutter-pos/lib/core/services/api_service.dart`):**
  - `ApiService` wraps `Dio` (`30s` connect/receive timeouts) and injects `X-Client-App` (`ClientAppIdentity.posDesktop`), `AppVersionHeaders.build()`, `Authorization: Bearer <token>` (from `AuthTokenStore` via `flutter_secure_storage`, or `SharedPreferences` in `ApiService.forTesting`), `DeviceHeaders` (`X-Terminal-Id`, `X-Register-Id` on shift/payment/POS paths), and `StoreScopedReads.addTo(options)` (powered by `StoreScopeRules` in `pos_core_commons`).
  - **No Refresh Token Flow:** Access tokens have a 12-hour TTL (`app.jwt.access-token-minutes: 720`). On `401` (excluding `/api/auth/login`, `/api/approvals`, `/api/auth/change-password`), `onError` clears the token, checks `code == 'SESSION_REVOKED'` (`onSessionRevoked`) or `DEVICE_TERMINATED` (`onDeviceTerminated`), and triggers `onUnauthorized` -> `authProvider.notifier.logout()` + `appNavigatorKey.currentState?.popUntil(...)` (wired once in `_PosAppState.initState`, `main.dart#L97-L114`).
  - **Live Permission Sync on 403:** On `403` (excluding `APPROVAL_REQUIRED`), `onForbidden` triggers `permissionSyncProvider.refreshNow()` (`GET /api/auth/me`).
  - **Rate-Limit Handling:** `429` extracts server `message` without logging the user out.
  - **Debug Logging:** Redacts bodies/headers in debug mode to prevent leaking passwords/Bearer tokens.
- **Idempotency Keys:**
  - POS Checkout (`frontend-flutter-pos/lib/features/pos/screens/payment_screen.dart#L537`): generates `final String _clientRef = const Uuid().v4();` once per checkout screen instance so retries after timeouts dedupe on `SaleService.findByClientRef` instead of creating duplicate sales.
  - Credit Collection (`credit_collection_dialog.dart#L55`): generates `'pos-${DateTime.now().microsecondsSinceEpoch}'` passed as `idempotencyKey`.
  - QR Menu (`frontend_flutter_qr_menu`): generates `uuid` `roundId` for Confirm-Order.
- **WebSocket Architecture (`ws_ticket.dart` & `qr_order_events_client.dart`):**
  - **Single-Use Ticket Auth:** Before connecting, `requestWsTicket()` calls `POST /api/ws/ticket` to obtain a 30-second, single-use `?ticket=` query parameter so Bearer JWTs never appear in WebSocket URLs or proxy/access logs.
  - **4 Dedicated Endpoints:** `/ws/qr-orders` (staff live events), `/ws/customer-display` (POS <-> customer screen relay), `/ws/scanner` (barcode phone <-> POS relay), and `/ws/catalog` (public QR menu catalog invalidation).
  - `QrOrderEventsClient` exposes broadcast `Stream<QrOrderEvent>` and `Stream<QrOrderEventsConnectionState>` (`disconnected`, `connecting`, `connected`) with `10s` `channel.ready` timeout and `2s` close/cancel timeouts.

### 2.3 Multi-Platform & Web Compatibility
- **`kIsWeb` & Conditional Imports:**
  - `WindowsRawPrinterTransport` (`features/pos/services/printing/windows_raw_printer_transport.dart`) uses Dart conditional imports: `import 'windows_raw_spooler_stub.dart' if (dart.library.io) 'windows_raw_spooler_io.dart';` so `win32`/`ffi` native calls never break Flutter Web compilation.
  - `AppConfig.apiBaseUrl` (`core/config/app_config.dart#L94`), `lan_address.dart`, `usb_printer_channel.dart` (`!kIsWeb && Platform.isAndroid`), and `windows_receipt_fit.dart` guard `dart:io`'s `Platform` with `!kIsWeb`.
  - `ApiService` documents that `MultipartFile.fromFile` needs `dart:io` and throws on web (web uploads must use bytes).
- **Resilient Desktop Startup (`main.dart` & `core/startup/startup_bootstrap.dart`):**
  - `StartupLog.openNextToExe()` skips file logging when `kIsWeb`, otherwise writes `startup_log.txt` next to `Platform.resolvedExecutable` (falling back to `Directory.systemTemp.path` if `Program Files` is read-only).
  - Runs inside `runZonedGuarded` with `FlutterError.onError` and `PlatformDispatcher.instance.onError`.
  - Every pre-frame init step uses `StartupBootstrap.step(..., timeout: 8s)` with fallback; if startup throws, `runApp(StartupBootstrap.errorApp(e, log))` opens a diagnostic window instead of dying as a silent background process.
  - **Power-Cut Recovery:** `StartupBootstrap.repairPreferences` (`!kIsWeb && (Platform.isWindows || Platform.isLinux)`) reads `shared_preferences.json` before `SharedPreferences.getInstance()`. If a power cut left NUL bytes / invalid JSON, `quarantineDamagedPreferences` renames it to `shared_preferences.corrupt-<stamp>.json` and regex-recovers `POS-<uuid>` (`flutter.terminal_id`) into a fresh JSON file so the terminal keeps its enrolled identity.

### 2.4 Notable UI & Feature Implementations
- **Khmer/English Localization & Typography:**
  - Generated `AppLocalizations` (`en`, `km`) via `flutter gen-l10n` + ARB files.
  - `KhmerTextScaler` (`core/utils/khmer_text_scaler.dart`) wraps `MaterialApp.builder` when locale is `km`. Uses **additive** scaling (`+2` for `<20px`, `+3` for `20–27px`, `+0` for `>=28px`) on top of the OS `MediaQuery.textScaler` rather than `TextScaler.linear(1.x)` so small Khmer labels gain readability without overflowing large cart totals.
- **PDF & Thermal Receipt Rendering:**
  - `KhmerPdfFont` (`features/pos/services/printing/khmer_pdf_font.dart`) embeds `NotoSans-Regular/Bold.ttf` (2,840 codepoints) as `base`/`bold` and `NotoSansKhmer-Regular/Bold.ttf` (175-codepoint Khmer-only subset with **zero** ASCII/digits/`$`) as `fontFallback`. Fonts are loaded **sequentially** (not `Future.wait`) because `flutter_test`'s mocked asset bundle drops concurrent `rootBundle.load` calls.
  - Known limitation documented in `khmer_pdf_font.dart`: `package:pdf`'s `fontFallback` is not weight-aware, so bold Latin + Khmer glyphs render Khmer in Regular weight.
  - `frontend_flutter_displayscreen_kitchen` renders Khmer-safe kitchen tickets via `Widget -> RepaintBoundary -> PNG -> pure B/W quantization (image package) -> pw.MemoryImage -> PDF`.
  - `WindowsRawPrinterTransport` uses Win32 `OpenPrinter`/`StartDocPrinter`/`StartPagePrinter`/`WritePrinter` (`RAW` datatype) because PDF driver printing feeds paper to the full 80x297mm form length, whereas `RAW` ESC/POS stops and triggers the auto-cutter immediately after the last line.
- **Responsive Layouts:**
  - `PosScreen` (`pos_screen.dart#L279-L315`): `LayoutBuilder` switches at `constraints.maxWidth >= 760` between a split-view (`Row` with `Expanded` product grid + fixed `380px` `CartPanel` sidebar) and a mobile/narrow `Column` with a bottom cart bar.
  - `KitchenDisplayScreen` (`kitchen_display_screen.dart#L251-L290`): `LayoutBuilder` switches at `constraints.maxWidth < 680` between a 3-tab `DefaultTabController` (`WAITING`, `COOKING`, `FINISHED`) and a 3-column `Row`.
- **Client RBAC & Feature-Module Gating:**
  - `RouteGuard` (`features/home/widgets/route_guard.dart`) watches `currentUserProvider` and `activeStoreFeaturesProvider`, enforcing **both** `RouteAccess.canOpen(user, route)` (RBAC permissions) **and** `features.allowsRoute(route)` (store type / licensed modules from `FeatureGate` in `pos_core_commons`). When `SUPER_ADMIN` disables a module in `ModuleKeys`, `FeatureGate.isEnabled` returns `false` so UI routes, providers, timers, and WebSocket listeners never mount.

---

## 3. System Design & Backend Integration Details

### 3.1 End-to-End Core Workflow: Order -> Backend -> Real-Time KDS
1. **Order Creation / Acceptance (POS / Waiter / QR Menu):**
   - Waiter/POS submits order (`SaleService`), or QR Menu submits `roundId`-idempotent order (`NEW_ORDER` broadcast).
   - Staff acceptance (`SaleService#accept`) or manual "Send to Kitchen" calls `KitchenTicketService.create(saleId)` or `createForManualSend(saleId)` (`backend-spring-boot/.../service/KitchenTicketService.java`).
2. **Backend Processing & Snapshotting:**
   - `KitchenTicketService.create` checks `FeatureModuleService.KITCHEN_DISPLAY`, rejects `VOID`/`REFUNDED` or `SUBMITTED`/`REJECTED` sales (allows `ACCEPTED` and `null` for POS-direct orders), checks `existsBySaleId(saleId)` (backed by unique DB constraint on `kitchen_tickets.sale_id`), snapshots `SaleLine`s into `KitchenTicketLine`s (so later sale edits don't mutate in-flight kitchen tickets), and saves `KitchenTicket` in `WAITING` status.
   - Inventory deduction during sale completion invokes `StockBatchService.deductFefo(store, product, qty, BusinessTime.today())` (`StockBatchService.java`), which acquires pessimistic `FOR UPDATE` locks (`findPositiveBatchesFefoForUpdate`) ordered by expiry, skips expired batches (`expiryDate < today`), and throws `CodedApiException("EXPIRED_STOCK_BLOCKED")` if unexpired batch stock cannot fulfill the quantity.
3. **Real-Time Broadcast to KDS & Waiter:**
   - `KitchenTicketService` calls `QrOrderBroadcastService.broadcastKitchenEvent("KITCHEN_TICKET_CREATED", saved)` (`QrOrderBroadcastService.java#L250`).
   - Connected KDS (`frontend_flutter_displayscreen_kitchen`) and POS/Waiter clients listening on `/ws/qr-orders?ticket=<30s-single-use-ticket>` receive the JSON event and refresh their ticket lists (`GET /api/kitchen-tickets`, up to `LIST_MAX_PAGE_SIZE = 500` in one catch-up request).

### 3.2 Multi-Store / Tenant Isolation, RBAC, Audit & Financial Integrity
- **Device-Bound Store Isolation (`StoreAccessService.java` & `StoreScopeRules`):**
  - Client `storeId` query/body params are treated strictly as a *request*, never proof.
  - `DeviceContextFilter` resolves the terminal ID from the signed JWT -> `Device` -> `Register` -> `Store`. `StoreAccessService` rejects requests naming any other store with `403` (no silent "store 1" fallback; `resolveStoreId` only infers a store when the user has *exactly one* permitted store).
  - On the client, `StoreScopeRules` (`pos_core_commons`) appends `storeId` to `GET` requests unless `allStores=true` or an `allStoresView` combinable endpoint (`/api/finance/**`, `*/summary`, `/api/shifts/z-report/history`) is active.
- **Role Hierarchy & RBAC (`RoleConstants.java`):**
  - `SUPER_ADMIN` (Vendor/System Maintainer; bypasses `FeatureGate` module switches) > `OWNER` (Client Business Owner) > `SYSTEM_ADMIN` (Client internal admin) > Staff roles.
  - `PROTECTED_ROLES` (`SUPER_ADMIN`, `OWNER`, `SYSTEM_ADMIN`) cannot be created via custom-role endpoints; `LOCKED_ROLES` (`SUPER_ADMIN`, `OWNER`) have immutable permission templates.
- **Two-Tier Audit Logging (`AuditLogInterceptor.java`):**
  - Intercepts every `/api/**` request (`GET`, `POST`, `PUT`, `PATCH`, `DELETE`, excluding `OPTIONS`/`HEAD` and audit-log reads to prevent recursion) asynchronously via `AuditService`, tagging `PLATFORM` vs `CLIENT` scope, `X-Client-App` (`ClientAppIdentity`), store, IP, status code, entity, and entityId.
- **Financial Integrity (X/Z/EOD Reports):**
  - `ZReportService.finalizeShift` (`ZReportService.java`) generates immutable `ShiftZReport` JSON snapshots (`SCHEMA_VERSION`, `reportNumber`, shift counts verified via `requireSameCount`, finalized timestamp) backed by `XReportService` and `DailyFinancialReportService`.

### 3.3 Automated Test Coverage (Exact Counts)
| Project | Test Files | Test Cases (`test`/`testWidgets` or `@Test`) | Primary Coverage Focus |
| :--- | :---: | :---: | :--- |
| `frontend-flutter-pos` | 252 | 2,409 | Cart/tax/money math, `ApiService` interceptors, `StartupBootstrap`, Khmer PDF/ESC-POS printing, `RouteGuard`, widgets |
| `frontend_flutter_mobile_app` | 71 | 509 | Mobile POS cart, discounts/rewards, printing, API/auth flows |
| `admin_panel_flutter_web` | 19 | 180 | Admin web routing, RBAC/feature gating, API services |
| `frontend_flutter_qr_menu` | 13 | 94 | `go_router` `/table/:token`, cart/roundId idempotency, catalog WS |
| `frontend_flutter_waiter_order` | 12 | 90 | Table ordering, kitchen ticket status sync |
| `frontend_flutter_displayscreen_kitchen` | 8 | 26 | KDS status columns, WS events, kitchen ticket PDF |
| `frontend_flutter_customer_screen` | 6 | 23 | Pairing flow, `/ws/customer-display` state rendering |
| `packages/pos_core_commons` | 3 | 23 | `FeatureGate`, `PagedResult`, `StoreScopeRules`, `TerminalIdStore`, `isJwtExpired`, `DialogHeader` |
| `frontend_flutter_barcode_scanner` | 2 | 4 | Barcode relay client |
| **Total Flutter / Dart** | **386** | **3,358** | — |
| `backend-spring-boot` | 283 | 2,721 | Spring Boot unit + Testcontainers MySQL (`1.19.6`, Docker API `1.44`) integration tests (FEFO, Z-reports, RBAC, WS, Flyway) |

---

## 4. Known Edge Cases, Bottlenecks & Architectural Trade-Offs

1. **Power-Cut Corrupt Preferences vs. Terminal Identity Loss (`frontend-flutter-pos/lib/core/startup/startup_bootstrap.dart`):**
   - *Problem:* Sudden power loss on Windows/Linux POS PCs corrupts `shared_preferences.json` with NUL bytes, crashing `SharedPreferences.getInstance()` before the first frame.
   - *Solution & Trade-off:* `StartupBootstrap.quarantineDamagedPreferences` quarantines corrupt files and regex-extracts `POS-<uuid>` (`terminal_id`) to preserve device enrollment. However, all other local prefs (cart draft, printer selection) are reset, and `TerminalIdStore` only runs a 500ms backup read/write hook—if `flutter_secure_storage` wasn't backed up, the device secret may still require re-enrollment.
2. **Raw `WebSocketChannel` + Catch-Up Re-Fetch vs. Incremental Delta Sync (`QrOrderEventsClient`, `KitchenTicketService.java`):**
   - *Design Choice:* Instead of STOMP/SockJS with sequence-numbered delta replay, the backend uses raw `WebSocketHandler` + 30s single-use `?ticket=` (`WsTicketController`) and pushes lightweight invalidation/event notifications (`KITCHEN_TICKET_CREATED`, `NEW_ORDER`).
   - *Trade-off:* Clients like Waiter/KDS re-fetch up to `LIST_MAX_PAGE_SIZE = 500` records in one `GET` on reconnect/event. Simple and resilient against missed WebSocket frames (paired with `LiveSessionRevoker` to sever sockets on role/password revocation), but creates bursty read amplification on busy shifts if sockets flap.
3. **Code Duplication Across 8 Apps vs. Thin `pos_core_commons` Package (`packages/pos_core_commons/`):**
   - *Design Choice:* `pos_core_commons` intentionally contains only pure Dart/SharedPreferences primitives (`TerminalIdStore`, `FeatureGate`, `StoreScopeRules`, `isJwtExpired`, `ClientAppIdentity`), while `ApiService` (Dio interceptors), `ws_ticket.dart`, `KhmerPdfFont`, and `esc_pos_utils_plus` printing pipelines are copied/adapted across `frontend-flutter-pos`, `frontend_flutter_mobile_app`, `frontend_flutter_waiter_order`, and `frontend_flutter_displayscreen_kitchen`.
   - *Trade-off:* Avoids transitive dependency/version conflicts (e.g., `frontend_flutter_qr_menu` uses `flutter_riverpod: ^2.6.1` and `go_router`, while `frontend-flutter-pos` pins `^2.4.9` and `win32`/`ffi`), but bug fixes in `ApiService` or thermal printing must be ported manually across multiple apps.
4. **No JWT Refresh Token (12-Hour Access Token) & Global Static Callbacks (`ApiService`, `application.yml`):**
   - *Design Choice:* Backend issues 720-minute (12h) JWTs with no `/refresh` endpoint. `ApiService` uses static callbacks (`ApiService.onUnauthorized`, `onSessionRevoked`, `onDeviceTerminated`, `onForbidden`, `onRegisterMismatch`) wired in `_PosAppState.initState()`.
   - *Trade-off:* Simplifies interceptor concurrency (no request-queueing/token-refresh mutex needed), relying on `401 SESSION_REVOKED` + `LiveSessionRevoker` for immediate revocation and `12h` TTL to cover a full cashier shift. However, static callbacks on `ApiService` couple networking directly to `PosApp` lifecycle and require careful teardown in tests (`ApiService.forTesting`).
5. **Windows Thermal Printing: Win32 `RAW` Spooler vs. `package:pdf` (`windows_raw_printer_transport.dart`, `khmer_pdf_font.dart`):**
   - *Problem:* Standard Windows PDF printing via `printing` feeds thermal paper to the driver's fixed 80x297mm form length, wasting paper and breaking auto-cut timing; meanwhile `NotoSansKhmer` lacks ASCII glyphs and `package:pdf` `fontFallback` ignores font weights.
   - *Solution & Trade-off:* `WindowsRawPrinterTransport` uses `dart:ffi` + `win32` (`OpenPrinter`/`WritePrinter` with `RAW` datatype) behind a `dart.library.io` conditional import, while `frontend_flutter_displayscreen_kitchen` rasterizes Flutter widgets via `RepaintBoundary` -> B/W quantized PNG -> PDF for Khmer-safe kitchen tickets. This solves Khmer shaping and paper-cut precision, at the cost of maintaining 4 separate print transports (Bluetooth, Android USB `MethodChannel`, raw TCP socket, Win32 `RAW` spooler) and bitmap rasterization overhead on KDS.
