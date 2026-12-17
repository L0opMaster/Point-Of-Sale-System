# Implementation Plan: RBAC, Store-Type & Whole-Project Improvements

## Goal Description

We have already completed and live-tested **Phase 1 & Phase 2** foundational fixes (media upload XSS prevention, cross-store IDOR fixes on `UserService.setRoles` and supplier payments, store-scoped `ApprovalService`, compact JWTs, `GlobalExceptionHandler` hardening, `AuthTokenStore` secure JWT storage, `storePolicyProvider` logout reset, and the 3-type `StoreType` system `RESTAURANT` / `CAFE` / `MINIMART` with `403 FEATURE_DISABLED` enforcement).

This plan covers **everything remaining to do, fix, and improve** across `MenaLeabTest`, organized into **5 medium, independently testable steps**:

```mermaid
flowchart LR
    S1["Step 1: Back Office General Staff RBAC Tier"] --> S2["Step 2: Production Security Hardening"]
    S2 --> S3["Step 3: Frontend UX, Gating & State Cleanup"]
    S3 --> S4["Step 4: Backend Performance (LAZY + SQL Scope)"]
    S4 --> S5["Step 5: Web Portability & Maintainability"]
```

---

## User Review Required

> [!IMPORTANT]
> **Step 1 introduces a 3rd RBAC tier ("Back Office General Staff")** via a new Flyway migration (`V210__backoffice_staff_scope.sql`). Existing `OWNER` and `SYSTEM_ADMIN` roles keep `SYSTEM_GLOBAL_ACCESS`, while Back Office general staff (e.g., HQ Accountant, HQ Purchasing, HQ HR) can hold `BACKOFFICE_ACCESS` so they can work across stores in Back Office **without** being bound to a physical POS register and **without** gaining Top Management powers (global security/role editing).

> [!WARNING]
> **Step 2 disables Swagger/OpenAPI by default in production** (`application.yml`) and restricts WebSocket origins to `app.cors.allowed-origins` (staying open in `local`/`dev` profiles). Also, **Step 4 changes `User.roles` and `Role.permissions` from `FetchType.EAGER` to `FetchType.LAZY`**, which requires running the full backend test suite to catch any service/controller that reads `user.getRoles()` outside a transaction.

---

## Open Questions

> [!NOTE]
> Please confirm before we begin executing:
> 1. **Which steps do you want included?** All 5 steps one-by-one (each tested before moving to the next), or a specific subset?
> 2. **Flutter Web target**: Do you want full Flutter Web compilation support for `frontend-flutter-pos` (Step 5's conditional `dart:io` imports), or is `frontend-flutter-pos` primarily Windows/Linux/Android while Web is mainly `admin_panel_flutter_web`?
> 3. **Companion apps (`kitchen`, `waiter`, `qr_menu`)**: Should we also add a `storeType` / `features` startup banner or guard in those apps after Step 5?

---

## Proposed Changes

### Step 1 — Back Office General Staff RBAC Tier (3-Tier Business Model)

Aligns RBAC with your exact business structure: **Back Office Management** (`SYSTEM_GLOBAL_ACCESS`) vs **Back Office General Staff** (`BACKOFFICE_ACCESS`) vs **Store Staff** (store-scoped + register-bound).

#### [NEW] [V210__backoffice_staff_scope.sql](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/backend-spring-boot/src/main/resources/db/migration/V210__backoffice_staff_scope.sql)
- Insert `BACKOFFICE_ACCESS` permission and assign it to Back Office roles (`ACCOUNTANT`, `OWNER`, `SYSTEM_ADMIN`) — never to `CASHIER` or store-only staff.

#### [MODIFY] [AuthConstants.java](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/security/AuthConstants.java)
- Add `public static final String PERM_BACKOFFICE_ACCESS = "PERM_BACKOFFICE_ACCESS";`.

#### [MODIFY] [DeviceContextFilter.java](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/security/DeviceContextFilter.java)
- In `mayRunUnplaced(...)`, allow callers holding `PERM_BACKOFFICE_ACCESS` (in addition to `PERM_SYSTEM_GLOBAL_ACCESS`) to use Back Office endpoints without a bound POS register, while POS register/sale endpoints still require register binding.

#### [MODIFY] [MeController.java](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/controller/MeController.java) & [device_binding_gate.dart](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/frontend-flutter-pos/lib/features/pos/widgets/device_binding_gate.dart)
- Return `backofficeAccess` in `/api/auth/me` so Back Office staff are not blocked by `DeviceBindingGate` on non-POS screens (Dashboard, Reports, Finance, Purchasing, HR) while still requiring a register to open `/pos`.

---

### Step 2 — Production Security Hardening (Backend)

Closes the remaining Medium security findings from [rbac_and_project_audit.md](file:///home/luffy/.gemini/antigravity-cli/brain/84e3c936-2cbd-4ee0-a6ac-314945fb642e/rbac_and_project_audit.md).

#### [MODIFY] [application.yml](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/backend-spring-boot/src/main/resources/application.yml) & [application-local.yml](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/backend-spring-boot/src/main/resources/application-local.yml)
- Disable Swagger/OpenAPI by default in `application.yml` (`springdoc.api-docs.enabled: ${SWAGGER_ENABLED:false}`, `springdoc.swagger-ui.enabled: ${SWAGGER_ENABLED:false}`) and enable it in `application-local.yml` / `application-dev.yml`.
- Lower `server.max-http-request-header-size` from `64KB` back to `16KB` (now safe since JWTs are ~250 bytes).
- Make `server.forward-headers-strategy` configurable (`${FORWARD_HEADERS_STRATEGY:none}`, set to `framework` only when behind a trusted proxy).

#### [MODIFY] [QrOrderWebSocketConfig.java](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/config/QrOrderWebSocketConfig.java) & [CatalogWebSocketConfig.java](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/config/CatalogWebSocketConfig.java)
- Inject `${app.cors.allowed-origins}` instead of hardcoding `.setAllowedOriginPatterns("*")`.

#### [MODIFY] [WebMvcConfig.java](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/config/WebMvcConfig.java)
- Add a lightweight response-header filter/interceptor for `/media/**` setting `X-Content-Type-Options: nosniff` and `Content-Security-Policy: default-src 'none'`.

#### [MODIFY] [AuthService.java](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/service/AuthService.java)
- Unify `"User inactive"` with `"Invalid credentials"` before password verification to prevent staff email enumeration.

---

### Step 3 — Frontend UX, Route Gating & Riverpod Cleanup

Fixes remaining frontend audit issues in `frontend-flutter-pos`.

#### [MODIFY] [pos_settings_screen.dart](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/frontend-flutter-pos/lib/features/pos/screens/pos_settings_screen.dart)
- Gate the two `StoreSettingsScreen` links (`open-store-settings`, `settings-limits-link`) behind `Permissions.hasAny(user, SettingsAccess.storeValues)` and open via `DrawerShellScope.maybeOf(context)?.open('/store-settings')` (with `RouteGuard` fallback).

#### [MODIFY] [main.dart](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/frontend-flutter-pos/lib/main.dart)
- Convert `PosApp` from `ConsumerWidget` to `ConsumerStatefulWidget` and wire `ApiService.onUnauthorized`, `onSessionRevoked`, `onForbidden`, `onRegisterMismatch`, and `ApprovalCoordinator.prompt` once in `initState()` (clearing in `dispose()`) instead of mutating static globals on every `build()`.

#### [MODIFY] [login_screen.dart](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/frontend-flutter-pos/lib/features/auth/screens/login_screen.dart)
- Add a `LayoutBuilder` responsive breakpoint (`< 800px` hides the left branding panel and reduces horizontal padding) so narrow web/tablet viewports never hit the 8.9px `Row` overflow.
- Remove non-functional dead controls ("Forgot password" / "Register" no-op taps) or display an informative "Contact your administrator" hint.

#### [DELETE] Unused dead code & dependencies
- Remove unused `sqflite` from [pubspec.yaml](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/frontend-flutter-pos/pubspec.yaml), unused `connectivity_provider.dart`, and unreachable `debug_settings_screen.dart` (after verifying zero references).

---

### Step 4 — Backend Performance (`LAZY` JPA & SQL Store Scoping)

Prevents N+1 queries and out-of-memory issues as multi-store transaction volume grows.

#### [MODIFY] [User.java](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/domain/User.java) & [Role.java](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/domain/Role.java)
- Change `@ManyToMany(fetch = FetchType.EAGER)` to `FetchType.LAZY` on `User.roles` and `Role.permissions`, and add `@EntityGraph(attributePaths = {"roles", "roles.permissions"})` on the specific repository query methods that genuinely need them (e.g., `UserRepository.findWithRolesByEmail`, `RoleRepository.findAllWithPermissions`).

#### [MODIFY] [PurchasingWorkflowService.java](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/service/PurchasingWorkflowService.java), [DeliveryNoteService.java](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/service/DeliveryNoteService.java), & [ShiftService.java](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/service/ShiftService.java)
- Replace unbounded `findAll()` + Java-side `storeScope.filterRows(...)` with repository-level `storeId IN (:storeIds)` queries so MySQL filters rows before loading them into JVM memory.

---

### Step 5 — Flutter Web Portability & Code Maintainability

#### [MODIFY] Conditional `dart:io` imports (if Flutter Web is a target)
- Split `startup_bootstrap.dart`, `lan_address.dart`, `report_file_saver.dart`, and `windows_receipt_fit.dart` into `_stub.dart` / `_io.dart` pairs (matching the existing `windows_dialog_foreground` pattern) so `flutter build web` compiles cleanly with zero `dart:io` errors.

#### [MODIFY] [analysis_options.yaml](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/frontend-flutter-pos/analysis_options.yaml) & [pom.xml](file:///home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest/backend-spring-boot/pom.xml)
- Re-enable high-value Dart safety lints (`unawaited_futures`, `cancel_subscriptions`, `close_sinks`, `use_build_context_synchronously`).
- Remove hardcoded DB credentials from `flyway-maven-plugin` in `pom.xml` and align plugin versions.

---

## Verification Plan

### Automated Tests
After **each step**, we will run the relevant automated suites before moving to the next step:
- **Backend** (in `MenaLeabTest/backend-spring-boot`):
  ```bash
  ./mvnw test -Dtest=StoreFeaturePolicyAndServiceTest,StoreScopeGuardTest,ApprovalServiceTest,PolicyGateTest,DeviceServiceTerminateTest,DeviceServiceForceUnbindTest
  ```
  Plus new unit tests for `BACKOFFICE_ACCESS`, `/media/**` headers, and `LAZY` JPA queries.
- **Frontend POS** (in `MenaLeabTest/frontend-flutter-pos`):
  ```bash
  flutter test test/store_type_features_test.dart test/auth_token_store_test.dart test/session_and_permission_sync_test.dart test/app_landing_test.dart test/drawer_permissions_test.dart test/stores_registers_screen_test.dart test/approval_limits_settings_test.dart
  ```
- **Admin Web Panel** (in `MenaLeabTest/admin_panel_flutter_web`):
  ```bash
  flutter test
  ```

### Manual Verification
1. Start backend (`./mvnw spring-boot:run`) and confirm Flyway `V210` migrates cleanly and `/swagger` is disabled when `SPRING_PROFILES_ACTIVE` is not `local`/`dev`.
2. Log in at `http://localhost:3000` as an `ACCOUNTANT` (Back Office General Staff) on an unbound browser — verify Dashboard/Reports/Finance open without `DeviceBindingGate`, while `/pos` still requires a bound register.
3. Resize the browser window on the Login screen to mobile width (< 600px) — confirm zero overflow warnings.
4. Run `flutter build web` (if Step 5 web portability is approved) and verify clean build output.
