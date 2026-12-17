# Roles and permissions map (read-only audit)

Prepared 2026-10-18 from the working tree (backend `MenaLeabTest/backend-spring-boot`, the POS and mobile Flutter apps, and the five other Flutter apps). **Nothing was changed or run**: no edits, no git, no database, no tests. Angular excluded. Facts below come from reading code and migrations; where a number comes from a screenshot of a running database it is marked *observed*.

## 0. Totals

- **Roles:** 5, all seeded by migrations (OWNER, MANAGER, CASHIER, ACCOUNTANT, SYSTEM_ADMIN). The API cannot create roles (`RoleController` only lists and edits permissions, `RoleController.java:27-72`).
- **Permissions:** 34 seeded by migrations (V2, V32, V33, V75, V92, V110, V120, V123, V135, V139, V141, V146, V163). One more name is checked by the backend but never defined: `PERM_EXPENSE_VIEW` (`ExpenseController.java:21`).
- **Per area:** MANAGEMENT 22 · SALE 8 · BOTH 4.
- **Endpoints:** 438 controller methods in 62 controllers; 398 carry a `@PreAuthorize`, 40 do not (section 6).
- **How authorities are built:** permission `X` in the database becomes the authority `PERM_X` (a name already starting with `PERM_` is kept: `JwtAuthFilter.java:53-56`); role `R` becomes `ROLE_R` (`JwtAuthFilter.java:49-51`). Both are read from the login token.

### Implicit rules not visible in the permission list

- **OWNER, ADMIN and SYSTEM_ADMIN get every permission in the database at login**, whatever `role_permissions` says (`AuthService.java:84-86`). So "OWNER has 33 permissions" on the Roles screen understates it; a permission that is not a row in `permissions` can never be held (the cause of the store-creation 403 fixed in V163).
- **Many endpoints check roles, not permissions** (`hasRole`/`hasAnyRole`: OWNER 219, MANAGER 187, ADMIN 132, ACCOUNTANT 86, CASHIER 34 uses). The permission list alone does not describe access.
- **There is no ADMIN role.** It is checked 132 times, and is the target of grants in V92, V146 and V163, but no migration creates it (`V2__seed.sql:5-9`, `V95__add_system_admin_user.sql:2-3`) and the API cannot create roles. Only a role inserted by hand would match.
- **SYSTEM_ADMIN is not accepted by any `hasRole` check** (none names it). It can pass only expressions that test a permission authority. Endpoints guarded only by `hasRole('ADMIN') or hasRole('OWNER')` (roles, users, memberships: `RoleController.java:27,33,40,54,64`, `UserController.java:32,38,54,60,66`, `PermissionController.java:23`) refuse SYSTEM_ADMIN.
- **Stores:** a role grants no store. `StoreAccessService.requireStoreAccess` (`StoreAccessService.java:60-72`) accepts only the store of the caller's bound register or an active `user_stores` membership. The single exception is the report scope: OWNER sees all stores (`StoreAccessService.java:115`, used by `GET /api/reports/inventory-valuation`).
- **Manager-override rules live in services, by role name:** `ShiftResolver.java:84-85` (`canManageAnyShift`: OWNER/MANAGER/ADMIN or SHIFT_MANAGE), `ShiftService.java:163,190,253`, refund and restore approval `SaleService.java:749-751` (a typed manager e-mail/password whose user has role MANAGER/OWNER/ADMIN), refund approval triggers `SaleService.java:2179-2190`.
- **Dev switches change everything:** `app.dev.disable-auth=true` skips the token and grants ROLE_OWNER + PERM_PRODUCT_MANAGE + PERM_POS_SALE to every request (`SecurityConfig.java:67-84`); `app.security.permit-all=true` grants every permission to every authenticated user (`JwtAuthFilter.java:67-72`). Both are `true` in `application-local.yml:5,7` and `permit-all` is `true` in `application-dev.yml:12`; the production default is false (`SecurityConfig.java:50,54`).
- **HTTP layer:** `GET /api/products/**` and `/api/categories/**` additionally require one of the roles OWNER, MANAGER, CASHIER, ACCOUNTANT, ADMIN (`SecurityConfig.java:104-105`); a user holding only the permission, with none of those roles, is refused before `@PreAuthorize`.
- **Dead helper:** `PermissionUtil.hasPermission` is never called (`security/PermissionUtil.java:10`).

## 1. Summary table: permissions

Roles column: seeded grants per the migrations; `*` = also holds it through the all-permissions-at-login rule. (OWNER's explicit grants are 33 after V163; the Roles screen showed 33 before V163 in the running database, *observed*, one more than the migrations give: CUSTOMER_VIEW is the only permission no migration grants to anyone, so it was probably granted from the Roles screen: unverified.)

| Area | Group | Permission (DB name → authority) | Meaning | Roles that have it |
|---|---|---|---|---|
| MANAGEMENT | Discounts | `DISCOUNT_MANAGE` → `PERM_DISCOUNT_MANAGE` | Create/edit/delete the named discount catalog | OWNER, MANAGER, SYSTEM_ADMIN* |
| MANAGEMENT | Discounts | `LOYALTY_MANAGE` → `PERM_LOYALTY_MANAGE` | Manage loyalty rewards and manual points adjustments | OWNER, MANAGER, SYSTEM_ADMIN* |
| MANAGEMENT | Inventory | `INVENTORY_ADJUST` → `PERM_INVENTORY_ADJUST` | Adjust stock levels (defined; never checked: INVENTORY_MANAGE is what is checked) | OWNER, MANAGER, SYSTEM_ADMIN |
| MANAGEMENT | Inventory | `INVENTORY_MANAGE` → `PERM_INVENTORY_MANAGE` | Stock in/adjust/counts, stock reads, valuation, productions, units | OWNER, MANAGER, SYSTEM_ADMIN |
| MANAGEMENT | Inventory | `TRANSFER_MANAGE` → `PERM_TRANSFER_MANAGE` | Create/process stock transfers; list store destinations | OWNER, MANAGER, SYSTEM_ADMIN* |
| MANAGEMENT | Products/Catalog | `PERM_CATEGORY_MANAGE` → `PERM_CATEGORY_MANAGE` | Create/edit/delete categories (name stored WITH the PERM_ prefix) | OWNER, MANAGER, SYSTEM_ADMIN |
| MANAGEMENT | Products/Catalog | `PERM_MODIFIER_MANAGE` → `PERM_MODIFIER_MANAGE` | Create/edit modifier groups and options (name stored WITH the PERM_ prefix) | OWNER, MANAGER, SYSTEM_ADMIN |
| MANAGEMENT | Products/Catalog | `PRODUCT_MANAGE` → `PERM_PRODUCT_MANAGE` | Create/edit products, prices, cost adjustment, product catalog admin | OWNER, MANAGER, SYSTEM_ADMIN |
| MANAGEMENT | Purchasing/Suppliers | `PURCHASE_MANAGE` → `PERM_PURCHASE_MANAGE` | Purchase orders, RFQs, goods receipts, returns, purchases | OWNER, MANAGER, SYSTEM_ADMIN |
| MANAGEMENT | Purchasing/Suppliers | `SUPPLIER_MANAGE` → `PERM_SUPPLIER_MANAGE` | Manage suppliers, supplier catalog, supplier bills | OWNER, MANAGER, SYSTEM_ADMIN |
| MANAGEMENT | Reports/Finance | `EXPENSE_MANAGE` → `PERM_EXPENSE_MANAGE` | Record/approve expenses and other income | OWNER, MANAGER, ACCOUNTANT, SYSTEM_ADMIN |
| MANAGEMENT | Reports/Finance | `REPORTS_VIEW` → `PERM_REPORTS_VIEW` | View reports (sales, financial, stock movements, X/Z report of others) | OWNER, MANAGER, ACCOUNTANT, SYSTEM_ADMIN |
| MANAGEMENT | Reports/Finance | `REPORT_VIEW` → `PERM_REPORT_VIEW` | Alias of REPORTS_VIEW (defined; never checked) | OWNER, MANAGER, ACCOUNTANT, SYSTEM_ADMIN |
| MANAGEMENT | Settings/Devices | `SETTINGS_MANAGE` → `PERM_SETTINGS_MANAGE` | System/business settings, registers (OR with shift manage) | OWNER, SYSTEM_ADMIN |
| MANAGEMENT | Stores | `STORE_MANAGE` → `PERM_STORE_MANAGE` | Create and edit stores (V163); StoreController also accepts roles OWNER/ADMIN | OWNER, SYSTEM_ADMIN |
| MANAGEMENT | Users/Roles | `ADMIN` → `PERM_ADMIN` | Elevated administrative access; authority PERM_ADMIN is OR'd into 54 expressions | OWNER, SYSTEM_ADMIN |
| MANAGEMENT | Users/Roles | `OWNER` → `PERM_OWNER` | Permission named OWNER (defined; never checked; the ROLE_OWNER role is what is checked) | OWNER, SYSTEM_ADMIN |
| MANAGEMENT | Users/Roles | `USERS_MANAGE` → `PERM_USERS_MANAGE` | Manage user accounts (defined; never checked: user endpoints use hasRole OWNER/ADMIN) | OWNER, SYSTEM_ADMIN |
| MANAGEMENT | Users/Roles (employees & payroll) | `EMPLOYEE_MANAGE` → `PERM_EMPLOYEE_MANAGE` | Manage employees, employee expenses, advances | OWNER, MANAGER, SYSTEM_ADMIN |
| MANAGEMENT | Users/Roles (employees & payroll) | `EMPLOYEE_VIEW` → `PERM_EMPLOYEE_VIEW` | View employee profiles and balances | OWNER, MANAGER, ACCOUNTANT, SYSTEM_ADMIN |
| MANAGEMENT | Users/Roles (employees & payroll) | `PAYROLL_MANAGE` → `PERM_PAYROLL_MANAGE` | Create, approve and pay payroll runs | OWNER, ACCOUNTANT, SYSTEM_ADMIN |
| MANAGEMENT | Users/Roles (employees & payroll) | `PAYROLL_VIEW` → `PERM_PAYROLL_VIEW` | View payroll runs and lines | OWNER, MANAGER, ACCOUNTANT, SYSTEM_ADMIN |
| SALE | Kitchen/Orders | `DINING_SESSION_MANAGE` → `PERM_DINING_SESSION_MANAGE` | Close a table's dining session | OWNER, MANAGER, CASHIER, SYSTEM_ADMIN* |
| SALE | Kitchen/Orders | `DINING_SESSION_VIEW` → `PERM_DINING_SESSION_VIEW` | View a table's dining session and its orders | OWNER, MANAGER, CASHIER, SYSTEM_ADMIN* |
| SALE | Kitchen/Orders | `RESERVATION_MANAGE` → `PERM_RESERVATION_MANAGE` | Create/confirm/cancel reservations | OWNER, MANAGER, CASHIER, SYSTEM_ADMIN* |
| SALE | Kitchen/Orders | `RESERVATION_VIEW` → `PERM_RESERVATION_VIEW` | View table reservations | OWNER, MANAGER, CASHIER, SYSTEM_ADMIN* |
| SALE | Refunds/Voids | `POS_REFUND` → `PERM_POS_REFUND` | Refund a sale (manager approval is also required above a threshold) | OWNER, MANAGER, SYSTEM_ADMIN* |
| SALE | Refunds/Voids | `VOID_SALE` → `PERM_VOID_SALE` | Void sales (defined; never checked by the backend: voiding is under POS_SALE) | OWNER, SYSTEM_ADMIN |
| SALE | Sales/Checkout | `PAYMENT_PROCESS` → `PERM_PAYMENT_PROCESS` | Process payments (defined; never checked by the backend) | OWNER, MANAGER, CASHIER, SYSTEM_ADMIN |
| SALE | Sales/Checkout | `POS_SALE` → `PERM_POS_SALE` | Create, hold, pay, void, restore, delete sales; open/close own shift; cash events; kitchen tickets; waiter orders; read the product catalog | OWNER, MANAGER, CASHIER, SYSTEM_ADMIN |
| BOTH | Kitchen/Orders | `HELD_TICKET_RELEASE` → `PERM_HELD_TICKET_RELEASE` | Force-release a stuck in-progress held ticket | OWNER, MANAGER, SYSTEM_ADMIN* |
| BOTH | Sales/Checkout (customers) | `CUSTOMER_MANAGE` → `PERM_CUSTOMER_MANAGE` | Create/edit customers, credit; used at the till to attach a customer | OWNER, MANAGER, CASHIER, SYSTEM_ADMIN |
| BOTH | Sales/Checkout (customers) | `CUSTOMER_VIEW` → `PERM_CUSTOMER_VIEW` | View customer records (defined; never checked; no migration grants it) | SYSTEM_ADMIN, OWNER* |
| BOTH | Shifts/Cash drawer | `SHIFT_MANAGE` → `PERM_SHIFT_MANAGE` | Manage any shift: list/history, approve or reject variance, cash events; also OR'd with POS_SALE for open/close | OWNER, MANAGER, SYSTEM_ADMIN |

## 2. Role table

| Role | Scope | Explicit permissions (migrations) | Effective at login | Seeded? | Notes |
|---|---|---|---|---|---|
| OWNER | No store implied. Needs a bound register or a store membership for inventory, purchasing, production, transfers, shifts; all-stores only in the inventory-valuation report | 33 | all 34 (`AuthService.java:84-86`) | yes, V2 | observed 33 on the Roles screen before V163 |
| MANAGER | store-scoped (membership/bound register) | 26 | 26 | yes, V2 | observed 26 before V163 (no STORE_MANAGE, no USERS_MANAGE, no SETTINGS_MANAGE) |
| CASHIER | store-scoped (membership/bound register); POS device bound to a register in practice | 7 | 7 | yes, V2 | observed 7 |
| ACCOUNTANT | not store-scoped for reports; no store access to inventory writes | 6 | 6 | yes, V2 | observed 6 |
| SYSTEM_ADMIN | no store implied | 25 (a snapshot: V95 granted what existed then, 24; V163 added STORE_MANAGE) | all 34 | yes, V95 | misses every permission added by V110-V146 explicitly, but gets them at login; fails all `hasRole` checks |
| ADMIN | n/a | 0 | n/a | **no, not seeded** | checked 132 times; grants to it in V92/V146/V163 match nothing |
| (waiter, kitchen, QR) | n/a | n/a | n/a | no role exists | comments state no dedicated waiter/kitchen permission or role exists and POS_SALE is reused (`KitchenTicketController.java:22`, `WaiterOrderController.java:19`) |

Store membership is a separate table, `user_stores` (V157): user ↔ store, active flag, no role. Managed by `PUT/DELETE /api/users/{id}/stores/{storeId}` (OWNER/ADMIN role), read by `GET /api/users/me/stores` (any signed-in user). No migration grants anyone a membership; users on bound POS devices do not need one.

## 3. Where each grant comes from (migrations)

V2 (roles OWNER/MANAGER/CASHIER/ACCOUNTANT; 10 permissions; OWNER all 10, MANAGER PRODUCT_MANAGE, POS_SALE, CUSTOMER_MANAGE, REPORTS_VIEW, INVENTORY_ADJUST, SHIFT_MANAGE, PAYMENT_PROCESS; CASHIER POS_SALE, CUSTOMER_MANAGE, PAYMENT_PROCESS; ACCOUNTANT REPORTS_VIEW) · V32 PERM_CATEGORY_MANAGE → OWNER, MANAGER · V33 PERM_MODIFIER_MANAGE → OWNER, MANAGER · V75 EXPENSE_MANAGE → OWNER, MANAGER, ACCOUNTANT; ADMIN → OWNER; REPORT_VIEW → OWNER, MANAGER, ACCOUNTANT; SUPPLIER_MANAGE, PURCHASE_MANAGE, INVENTORY_MANAGE → OWNER, MANAGER; OWNER → OWNER; CUSTOMER_VIEW → nobody · V92 EMPLOYEE_VIEW/MANAGE, PAYROLL_VIEW/MANAGE → OWNER, ADMIN(no-op); MANAGER gets EMPLOYEE_VIEW/MANAGE, PAYROLL_VIEW; ACCOUNTANT gets EMPLOYEE_VIEW, PAYROLL_VIEW/MANAGE · V95 SYSTEM_ADMIN role + every permission existing then · V110 TRANSFER_MANAGE → OWNER, MANAGER · V120 RESERVATION_VIEW/MANAGE and V123 DINING_SESSION_VIEW/MANAGE → CASHIER, MANAGER, OWNER · V135 LOYALTY_MANAGE, V139 HELD_TICKET_RELEASE, V141 DISCOUNT_MANAGE → OWNER, MANAGER · V146 POS_REFUND → OWNER, MANAGER (ADMIN no-op) · V163 STORE_MANAGE → OWNER, SYSTEM_ADMIN (ADMIN no-op).

## 4. Flutter: where roles/permissions are checked

| App | Where | Rule | Backend counterpart |
|---|---|---|---|
| POS | `core/utils/financial_access.dart:19-33`, `_pos_drawer.dart:121-122`, `reports_hub_screen.dart:37`, `finance_entries_screen.dart:51-52` | financial reports: REPORTS_VIEW or OWNER/MANAGER; expenses: EXPENSE_MANAGE or OWNER/ADMIN/MANAGER; other income + ACCOUNTANT | Report and finance endpoints (section 5): same intent |
| POS | `core/utils/shift_access.dart:11-30`; `shift_screen.dart:98-100,122,150`; `shift_history_screen.dart:177` | approve/decide shifts and Force Close: OWNER/MANAGER/ADMIN or SHIFT_MANAGE | ShiftController.java:72-85 (SHIFT_MANAGE or MANAGER/OWNER); force-close credential check in ShiftService (override by role) |
| POS | `core/utils/register_access.dart` (`canManageDeviceRegister`, `canManageStores`); `register_device_screen.dart:46`; `stores_registers_screen.dart:191-192` | device/register: OWNER/MANAGER/ADMIN or SHIFT_MANAGE; stores: OWNER/ADMIN or STORE_MANAGE | DeviceController.java:16, RegisterController.java:16-17, StoreController.java |
| POS | `_pos_drawer.dart:118-119,155,198` | Order Audit Log and Discounts menu entries only for roles OWNER/MANAGER | OrderAuditLogController.java:30 (OWNER/MANAGER); DiscountController.java:26-27 (DISCOUNT_MANAGE or OWNER/MANAGER) |
| POS | `open_ticket_page.dart:329-339` | stuck-ticket release: roles OWNER/MANAGER/ADMIN | HeldTicketController.java:83 (HELD_TICKET_RELEASE or those roles) |
| POS | `core/providers/company_provider.dart:15`, `settings_service.dart:28` | comments only: settings read uses a cashier-readable endpoint | SettingsController.java:38,50,67,153 (isAuthenticated) |
| mobile | `features/shell/more_page.dart:46,81-83`; `core/utils/financial_access.dart` | same as the POS drawer (OWNER/MANAGER for discounts and audit log) | same as POS |
| kitchen display, waiter order | `account_settings_screen.dart` only prints `user.roles` | no checks; any signed-in user with POS_SALE may use them | KitchenTicketController / WaiterOrderController: PERM_POS_SALE |
| QR menu, customer screen, barcode scanner | no role or permission code | public (`/api/public/qr/**`) or WebSocket relay without login | SecurityConfig.java:88-89,98-99 permitAll |
| POS, mobile | all other drawer entries (Items, Inventory, Employees, Customers, Settings, Roles, Permissions, Shifts, Receipts...) | **no UI check**: shown to every signed-in user (a cashier sees them); the backend answers 403 | see section 5 |

No Flutter check was found that has no backend counterpart (the UI mirrors the backend), but the UI offers far more than a role can use, and some mirrors use different rules from the backend (section 7, item 9).

## 5. Permissions → backend endpoints

### `PERM_DISCOUNT_MANAGE`  (MANAGEMENT, Discounts)
- Meaning: Create/edit/delete the named discount catalog
- Flutter: POS drawer: Discounts entry shown to roles OWNER/MANAGER (_pos_drawer.dart:119,198); mobile more_page.dart:82-83
- Roles: OWNER, MANAGER, SYSTEM_ADMIN*
- Backend endpoints (4): `GET /api/discounts` (DiscountController.java:33); `POST /api/discounts` (DiscountController.java:39); `PUT /api/discounts/{id}` (DiscountController.java:45); `DELETE /api/discounts/{id}` (DiscountController.java:52)

### `PERM_LOYALTY_MANAGE`  (MANAGEMENT, Discounts)
- Meaning: Manage loyalty rewards and manual points adjustments
- Flutter: POS Rewards (no UI check)
- Roles: OWNER, MANAGER, SYSTEM_ADMIN*
- Backend endpoints (3): `POST /api/loyalty/rewards` (LoyaltyController.java:32); `PUT /api/loyalty/rewards/{id}` (LoyaltyController.java:38); `POST /api/loyalty/customers/{customerId}/points/adjust` (LoyaltyController.java:58)

### `PERM_INVENTORY_ADJUST`  (MANAGEMENT, Inventory)
- Meaning: Adjust stock levels (defined; never checked: INVENTORY_MANAGE is what is checked)
- Flutter: none
- Roles: OWNER, MANAGER, SYSTEM_ADMIN
- Backend endpoints: **none: never checked by `@PreAuthorize`**

### `PERM_INVENTORY_MANAGE`  (MANAGEMENT, Inventory)
- Meaning: Stock in/adjust/counts, stock reads, valuation, productions, units
- Flutter: POS+mobile Inventory screens (no UI check; the POS store gate needs a bound register)
- Roles: OWNER, MANAGER, SYSTEM_ADMIN
- Backend endpoints (47): `GET /api/daily-purchases` (DailyPurchaseController.java:37); `GET /api/daily-purchases/summary` (DailyPurchaseController.java:45); `POST /api/daily-purchases` (DailyPurchaseController.java:53); `PUT /api/daily-purchases/{id}` (DailyPurchaseController.java:60); `DELETE /api/daily-purchases/{id}` (DailyPurchaseController.java:67); `GET /api/goods-receipts` (GoodsReceiptController.java:22); `GET /api/goods-receipts/{id}` (GoodsReceiptController.java:28); `POST /api/goods-receipts` (GoodsReceiptController.java:34); `GET /api/inventory/stocks` (InventoryController.java:26); `POST /api/inventory/stocks/in` (InventoryController.java:33); `POST /api/inventory/stock-in` (InventoryController.java:40); `POST /api/inventory/stocks/adjust` (InventoryController.java:47); `POST /api/inventory/adjust` (InventoryController.java:54); `GET /api/inventory/valuation` (InventoryController.java:61); `GET /api/inventory/movements` (InventoryController.java:68); `GET /api/inventory/counts` (InventoryController.java:75); `POST /api/inventory/counts/entry` (InventoryController.java:84); `POST /api/inventory/counts/post` (InventoryController.java:92); `POST /api/inventory/snapshots` (InventorySnapshotController.java:27); `GET /api/products/inventory-catalog` (ProductController.java:51); `GET /api/products/purchasable-catalog` (ProductController.java:60); `GET /api/products/{id}/history` (ProductController.java:121); `GET /api/product-conversions` (ProductConversionController.java:22); `POST /api/product-conversions` (ProductConversionController.java:28); `PUT /api/product-conversions/{id}` (ProductConversionController.java:34); `POST /api/product-conversions/execute` (ProductConversionController.java:41); `GET /api/production/recipes` (ProductionController.java:31); `POST /api/production/recipes` (ProductionController.java:37); `PUT /api/production/recipes/{id}` (ProductionController.java:44); `DELETE /api/production/recipes/{id}` (ProductionController.java:53); `GET /api/production/orders` (ProductionController.java:59); `POST /api/production/orders` (ProductionController.java:65); `POST /api/production/orders/check-availability` (ProductionController.java:72); `POST /api/production/orders/{id}/start` (ProductionController.java:79); `POST /api/production/orders/{id}/complete` (ProductionController.java:85); `POST /api/production/orders/{id}/cancel` (ProductionController.java:93); `GET /api/purchase-attachments` (PurchaseAttachmentController.java:22); `GET /api/purchase-returns` (PurchaseReturnController.java:22); `GET /api/purchase-returns/{id}` (PurchaseReturnController.java:28); `POST /api/purchase-returns` (PurchaseReturnController.java:34); `GET /api/purchasing/dashboard` (PurchasingInsightsController.java:21); `GET /api/purchasing/activities/{documentType}/{documentId}` (PurchasingInsightsController.java:27); `GET /api/stores` (StoreController.java:32); `GET /api/supplier-catalog` (SupplierCatalogController.java:22); `GET /api/suppliers` (SupplierController.java:25); `GET /api/suppliers/{id}` (SupplierController.java:34); `GET /api/units` (UnitController.java:30)

### `PERM_TRANSFER_MANAGE`  (MANAGEMENT, Inventory)
- Meaning: Create/process stock transfers; list store destinations
- Flutter: POS+mobile Transfer Orders (no UI check)
- Roles: OWNER, MANAGER, SYSTEM_ADMIN*
- Backend endpoints (8): `GET /api/products/{id}/history` (ProductController.java:121); `GET /api/inventory/transfers` (StockTransferController.java:22); `POST /api/inventory/transfers` (StockTransferController.java:28); `POST /api/inventory/transfers/{id}/complete` (StockTransferController.java:34); `POST /api/inventory/transfers/{id}/cancel` (StockTransferController.java:40); `GET /api/stores` (StoreController.java:32); `GET /api/stores/destinations` (StoreController.java:43); `GET /api/units` (UnitController.java:30)

### `PERM_CATEGORY_MANAGE`  (MANAGEMENT, Products/Catalog)
- Meaning: Create/edit/delete categories (name stored WITH the PERM_ prefix)
- Flutter: POS+mobile Categories (no UI check)
- Roles: OWNER, MANAGER, SYSTEM_ADMIN
- Backend endpoints (3): `GET /api/categories` (CategoryController.java:22); `POST /api/categories` (CategoryController.java:28); `PUT /api/categories/{id}` (CategoryController.java:34)

### `PERM_MODIFIER_MANAGE`  (MANAGEMENT, Products/Catalog)
- Meaning: Create/edit modifier groups and options (name stored WITH the PERM_ prefix)
- Flutter: POS+mobile Modifiers (no UI check)
- Roles: OWNER, MANAGER, SYSTEM_ADMIN
- Backend endpoints (10): `GET /api/modifiers/groups` (ModifierController.java:21); `POST /api/modifiers/groups` (ModifierController.java:27); `PUT /api/modifiers/groups/{id}` (ModifierController.java:34); `DELETE /api/modifiers/groups/{id}` (ModifierController.java:41); `POST /api/modifiers/groups/{groupId}/options` (ModifierController.java:47); `PUT /api/modifiers/options/{id}` (ModifierController.java:54); `DELETE /api/modifiers/options/{id}` (ModifierController.java:61); `GET /api/modifiers/groups/{groupId}/products` (ModifierController.java:67); `PUT /api/modifiers/groups/{groupId}/products` (ModifierController.java:73); `GET /api/modifiers/products/{productId}` (ModifierController.java:79)

### `PERM_PRODUCT_MANAGE`  (MANAGEMENT, Products/Catalog)
- Meaning: Create/edit products, prices, cost adjustment, product catalog admin
- Flutter: POS+mobile Item Management (screens are listed for every user; backend decides)
- Roles: OWNER, MANAGER, SYSTEM_ADMIN
- Backend endpoints (46): `GET /api/modifiers/groups` (ModifierController.java:21); `POST /api/modifiers/groups` (ModifierController.java:27); `PUT /api/modifiers/groups/{id}` (ModifierController.java:34); `DELETE /api/modifiers/groups/{id}` (ModifierController.java:41); `POST /api/modifiers/groups/{groupId}/options` (ModifierController.java:47); `PUT /api/modifiers/options/{id}` (ModifierController.java:54); `DELETE /api/modifiers/options/{id}` (ModifierController.java:61); `GET /api/modifiers/groups/{groupId}/products` (ModifierController.java:67); `PUT /api/modifiers/groups/{groupId}/products` (ModifierController.java:73); `GET /api/modifiers/products/{productId}` (ModifierController.java:79); `GET /api/price-lists` (PriceListController.java:22); `POST /api/price-lists` (PriceListController.java:28); `PUT /api/price-lists/{id}` (PriceListController.java:34); `GET /api/products` (ProductController.java:23); `GET /api/products/pos-catalog` (ProductController.java:39); `GET /api/products/inventory-catalog` (ProductController.java:51); `GET /api/products/purchasable-catalog` (ProductController.java:60); `POST /api/products` (ProductController.java:66); `GET /api/products/generate-sku` (ProductController.java:77); `GET /api/products/generate-barcode` (ProductController.java:83); `GET /api/products/{id}` (ProductController.java:89); `PUT /api/products/{id}` (ProductController.java:95); `PUT /api/products/{id}/cost` (ProductController.java:102); `DELETE /api/products/{id}` (ProductController.java:109); `POST /api/products/{id}/archive` (ProductController.java:115); `GET /api/products/{id}/history` (ProductController.java:121); `POST /api/products/seed-samples` (ProductController.java:127); `GET /api/product-conversions` (ProductConversionController.java:22); `POST /api/product-conversions` (ProductConversionController.java:28); `PUT /api/product-conversions/{id}` (ProductConversionController.java:34); `GET /api/production/recipes` (ProductionController.java:31); `POST /api/production/recipes` (ProductionController.java:37); `PUT /api/production/recipes/{id}` (ProductionController.java:44); `DELETE /api/production/recipes/{id}` (ProductionController.java:53); `GET /api/tables` (TableController.java:23); `GET /api/tables/active` (TableController.java:29); `GET /api/tables/stats` (TableController.java:35); `GET /api/tables/{id}` (TableController.java:41); `POST /api/tables` (TableController.java:47); `PUT /api/tables/{id}` (TableController.java:53); `DELETE /api/tables/{id}` (TableController.java:60); `POST /api/tables/{id}/qr-token` (TableController.java:66); `POST /api/tables/{id}/qr-token/regenerate` (TableController.java:72); `PUT /api/tables/bulk/status` (TableController.java:78); `POST /api/tables/bulk/delete` (TableController.java:84); `GET /api/units` (UnitController.java:30)

### `PERM_PURCHASE_MANAGE`  (MANAGEMENT, Purchasing/Suppliers)
- Meaning: Purchase orders, RFQs, goods receipts, returns, purchases
- Flutter: POS+mobile Purchase Orders (no UI check)
- Roles: OWNER, MANAGER, SYSTEM_ADMIN
- Backend endpoints (57): `GET /api/daily-purchases` (DailyPurchaseController.java:37); `GET /api/daily-purchases/summary` (DailyPurchaseController.java:45); `POST /api/daily-purchases` (DailyPurchaseController.java:53); `PUT /api/daily-purchases/{id}` (DailyPurchaseController.java:60); `DELETE /api/daily-purchases/{id}` (DailyPurchaseController.java:67); `GET /api/finance/ap-summary` (FinanceController.java:24); `GET /api/finance/ap-ledger` (FinanceController.java:36); `GET /api/goods-receipts` (GoodsReceiptController.java:22); `GET /api/goods-receipts/{id}` (GoodsReceiptController.java:28); `POST /api/goods-receipts` (GoodsReceiptController.java:34); `GET /api/products/purchasable-catalog` (ProductController.java:60); `GET /api/products/{id}/history` (ProductController.java:121); `GET /api/purchase-attachments` (PurchaseAttachmentController.java:22); `POST /api/purchase-attachments` (PurchaseAttachmentController.java:30); `GET /api/purchases` (PurchaseController.java:32); `POST /api/purchases` (PurchaseController.java:38); `POST /api/purchases/{id}/receive` (PurchaseController.java:44); `POST /api/purchases/{id}/pay` (PurchaseController.java:50); `GET /api/purchase-orders` (PurchaseOrderController.java:27); `GET /api/purchase-orders/{id}` (PurchaseOrderController.java:45); `POST /api/purchase-orders` (PurchaseOrderController.java:51); `PUT /api/purchase-orders/{id}` (PurchaseOrderController.java:58); `POST /api/purchase-orders/{id}/{action}` (PurchaseOrderController.java:65); `GET /api/purchase-returns` (PurchaseReturnController.java:22); `GET /api/purchase-returns/{id}` (PurchaseReturnController.java:28); `POST /api/purchase-returns` (PurchaseReturnController.java:34); `GET /api/purchase-rfqs` (PurchaseRfqController.java:22); `GET /api/purchase-rfqs/{id}` (PurchaseRfqController.java:28); `POST /api/purchase-rfqs` (PurchaseRfqController.java:34); `PUT /api/purchase-rfqs/{id}` (PurchaseRfqController.java:40); `POST /api/purchase-rfqs/{id}/{action}` (PurchaseRfqController.java:46); `POST /api/purchase-rfqs/{id}/convert-to-po` (PurchaseRfqController.java:52); `GET /api/purchasing/dashboard` (PurchasingInsightsController.java:21); `GET /api/purchasing/activities/{documentType}/{documentId}` (PurchasingInsightsController.java:27); `GET /api/stores` (StoreController.java:32); `GET /api/supplier-catalog` (SupplierCatalogController.java:22); `POST /api/supplier-catalog` (SupplierCatalogController.java:28); `PUT /api/supplier-catalog/{id}` (SupplierCatalogController.java:34); `GET /api/suppliers` (SupplierController.java:25); `GET /api/suppliers/{id}` (SupplierController.java:34); `POST /api/suppliers` (SupplierController.java:40); `PUT /api/suppliers/{id}` (SupplierController.java:46); `DELETE /api/suppliers/{id}` (SupplierController.java:52); `GET /api/supplier-invoices` (SupplierInvoiceController.java:29); `GET /api/supplier-invoices/{id}` (SupplierInvoiceController.java:47); `POST /api/supplier-invoices` (SupplierInvoiceController.java:53); `PUT /api/supplier-invoices/{id}` (SupplierInvoiceController.java:64); `POST /api/supplier-invoices/{id}/void` (SupplierInvoiceController.java:76); `DELETE /api/supplier-invoices/{id}` (SupplierInvoiceController.java:83); `POST /api/supplier-invoices/{id}/match-check` (SupplierInvoiceController.java:89); `GET /api/supplier-payments` (SupplierPaymentController.java:28); `GET /api/supplier-payments/{id}` (SupplierPaymentController.java:45); `POST /api/supplier-payments` (SupplierPaymentController.java:51); `PUT /api/supplier-payments/{id}` (SupplierPaymentController.java:58); `DELETE /api/supplier-payments/{id}` (SupplierPaymentController.java:67); `GET /api/units` (UnitController.java:30); `GET /api/users` (UserController.java:26)

### `PERM_SUPPLIER_MANAGE`  (MANAGEMENT, Purchasing/Suppliers)
- Meaning: Manage suppliers, supplier catalog, supplier bills
- Flutter: POS+mobile Suppliers (no UI check)
- Roles: OWNER, MANAGER, SYSTEM_ADMIN
- Backend endpoints (28): `GET /api/finance/ap-summary` (FinanceController.java:24); `GET /api/finance/ap-ledger` (FinanceController.java:36); `GET /api/goods-receipts` (GoodsReceiptController.java:22); `GET /api/goods-receipts/{id}` (GoodsReceiptController.java:28); `GET /api/purchase-attachments` (PurchaseAttachmentController.java:22); `POST /api/purchase-attachments` (PurchaseAttachmentController.java:30); `GET /api/purchase-orders` (PurchaseOrderController.java:27); `GET /api/purchase-orders/{id}` (PurchaseOrderController.java:45); `GET /api/purchase-returns` (PurchaseReturnController.java:22); `GET /api/purchase-returns/{id}` (PurchaseReturnController.java:28); `GET /api/purchase-rfqs` (PurchaseRfqController.java:22); `GET /api/purchase-rfqs/{id}` (PurchaseRfqController.java:28); `GET /api/purchasing/dashboard` (PurchasingInsightsController.java:21); `GET /api/purchasing/activities/{documentType}/{documentId}` (PurchasingInsightsController.java:27); `GET /api/supplier-catalog` (SupplierCatalogController.java:22); `POST /api/supplier-catalog` (SupplierCatalogController.java:28); `PUT /api/supplier-catalog/{id}` (SupplierCatalogController.java:34); `GET /api/suppliers` (SupplierController.java:25); `GET /api/suppliers/{id}` (SupplierController.java:34); `POST /api/suppliers` (SupplierController.java:40); `PUT /api/suppliers/{id}` (SupplierController.java:46); `DELETE /api/suppliers/{id}` (SupplierController.java:52); `GET /api/supplier-invoices` (SupplierInvoiceController.java:29); `GET /api/supplier-invoices/{id}` (SupplierInvoiceController.java:47); `POST /api/supplier-invoices/{id}/match-check` (SupplierInvoiceController.java:89); `GET /api/supplier-payments` (SupplierPaymentController.java:28); `GET /api/supplier-payments/{id}` (SupplierPaymentController.java:45); `GET /api/users` (UserController.java:26)

### `PERM_EXPENSE_MANAGE`  (MANAGEMENT, Reports/Finance)
- Meaning: Record/approve expenses and other income
- Flutter: FinancialAccess.canManageExpenses/canManageOtherIncome (financial_access.dart:25-33), finance_entries_screen.dart:51-52
- Roles: OWNER, MANAGER, ACCOUNTANT, SYSTEM_ADMIN
- Backend endpoints (23): `GET /api/daily-purchases` (DailyPurchaseController.java:37); `GET /api/daily-purchases/summary` (DailyPurchaseController.java:45); `POST /api/daily-purchases` (DailyPurchaseController.java:53); `PUT /api/daily-purchases/{id}` (DailyPurchaseController.java:60); `DELETE /api/daily-purchases/{id}` (DailyPurchaseController.java:67); `GET /api/expense-categories` (ExpenseCategoryController.java:29); `POST /api/expense-categories` (ExpenseCategoryController.java:35); `PUT /api/expense-categories/{id}` (ExpenseCategoryController.java:41); `DELETE /api/expense-categories/{id}` (ExpenseCategoryController.java:48); `GET /api/expenses` (ExpenseController.java:33); `GET /api/expenses/summary` (ExpenseController.java:43); `POST /api/expenses` (ExpenseController.java:49); `PUT /api/expenses/{id}` (ExpenseController.java:55); `DELETE /api/expenses/{id}` (ExpenseController.java:74); `GET /api/other-income-categories` (OtherIncomeCategoryController.java:27); `POST /api/other-income-categories` (OtherIncomeCategoryController.java:33); `PUT /api/other-income-categories/{id}` (OtherIncomeCategoryController.java:39); `DELETE /api/other-income-categories/{id}` (OtherIncomeCategoryController.java:45); `GET /api/other-incomes` (OtherIncomeController.java:29); `GET /api/other-incomes/summary` (OtherIncomeController.java:39); `POST /api/other-incomes` (OtherIncomeController.java:45); `PUT /api/other-incomes/{id}` (OtherIncomeController.java:51); `DELETE /api/other-incomes/{id}` (OtherIncomeController.java:69)

### `PERM_REPORTS_VIEW`  (MANAGEMENT, Reports/Finance)
- Meaning: View reports (sales, financial, stock movements, X/Z report of others)
- Flutter: POS drawer + reports hub: FinancialAccess.canViewFinancialReports (REPORTS_VIEW or OWNER/MANAGER) financial_access.dart:19-21, _pos_drawer.dart:121-122, reports_hub_screen.dart:37; mobile financial_access.dart
- Roles: OWNER, MANAGER, ACCOUNTANT, SYSTEM_ADMIN
- Backend endpoints (42): `GET /api/other-income-categories` (OtherIncomeCategoryController.java:27); `GET /api/other-incomes` (OtherIncomeController.java:29); `GET /api/other-incomes/summary` (OtherIncomeController.java:39); `GET /api/reports/daily` (ReportController.java:40); `GET /api/reports/daily-z-report.pdf` (ReportController.java:52); `GET /api/reports/sales` (ReportController.java:60); `GET /api/reports/sales-summary` (ReportController.java:77); `GET /api/reports/sales-by-item` (ReportController.java:92); `GET /api/reports/sales-by-modifier` (ReportController.java:106); `GET /api/reports/discounts` (ReportController.java:119); `GET /api/reports/tax-report` (ReportController.java:132); `GET /api/reports/purchase-summary` (ReportController.java:145); `GET /api/reports/payment-in-out` (ReportController.java:155); `GET /api/reports/expense` (ReportController.java:168); `GET /api/reports/profit-loss` (ReportController.java:184); `GET /api/reports/cogs` (ReportController.java:194); `GET /api/reports/income` (ReportController.java:207); `GET /api/reports/gross-profit` (ReportController.java:217); `GET /api/reports/purchase-cost` (ReportController.java:230); `GET /api/reports/daily.csv` (ReportController.java:239); `GET /api/reports/top-products.csv` (ReportController.java:252); `GET /api/reports/cashiers.csv` (ReportController.java:268); `GET /api/reports/tax` (ReportController.java:283); `GET /api/reports/payables` (ReportController.java:289); `GET /api/reports/monthly` (ReportController.java:295); `GET /api/reports/top-products` (ReportController.java:301); `GET /api/reports/payment-mix` (ReportController.java:313); `GET /api/reports/cashier-performance` (ReportController.java:326); `GET /api/reports/inventory-valuation` (ReportController.java:339); `GET /api/reports/category-performance` (ReportController.java:349); `GET /api/reports/stock-movements` (ReportController.java:362); `GET /api/reports/audit-trail` (ReportController.java:370); `GET /api/reports/audit-category` (ReportController.java:378); `GET /api/reports/login-history` (ReportController.java:387); `GET /api/reports/stock-adjustments-audit` (ReportController.java:395); `GET /api/reports/stock-count-variance` (ReportController.java:403); `GET /api/reports/cash-adjustments` (ReportController.java:411); `GET /api/reports/stock-movements.csv` (ReportController.java:419); `GET /api/reports/shift-summary` (ReportController.java:442); `GET /api/shifts/{id}/x-report` (XReportController.java:32); `GET /api/shifts/{id}/z-report` (ZReportController.java:29); `GET /api/shifts/z-report/history` (ZReportController.java:40)

### `PERM_REPORT_VIEW`  (MANAGEMENT, Reports/Finance)
- Meaning: Alias of REPORTS_VIEW (defined; never checked)
- Flutter: none
- Roles: OWNER, MANAGER, ACCOUNTANT, SYSTEM_ADMIN
- Backend endpoints: **none: never checked by `@PreAuthorize`**

### `PERM_SETTINGS_MANAGE`  (MANAGEMENT, Settings/Devices)
- Meaning: System/business settings, registers (OR with shift manage)
- Flutter: POS+mobile Settings (no UI check)
- Roles: OWNER, SYSTEM_ADMIN
- Backend endpoints (38): `GET /api/registers` (RegisterController.java:27); `POST /api/registers` (RegisterController.java:33); `PUT /api/registers/{id}` (RegisterController.java:39); `GET /api/settings` (SettingsController.java:26); `PUT /api/settings` (SettingsController.java:32); `PUT /api/settings/business` (SettingsController.java:44); `PUT /api/settings/invoice` (SettingsController.java:56); `PUT /api/settings/general` (SettingsController.java:73); `GET /api/settings/company-profile` (SettingsController.java:79); `PUT /api/settings/company-profile` (SettingsController.java:85); `GET /api/settings/tax` (SettingsController.java:92); `PUT /api/settings/tax` (SettingsController.java:98); `GET /api/settings/printers` (SettingsController.java:104); `PUT /api/settings/printers` (SettingsController.java:110); `GET /api/settings/payment-methods` (SettingsController.java:116); `GET /api/settings/payment-methods/{id}` (SettingsController.java:126); `POST /api/settings/payment-methods` (SettingsController.java:132); `PUT /api/settings/payment-methods/{id}` (SettingsController.java:139); `PATCH /api/settings/payment-methods/{id}/status` (SettingsController.java:146); `GET /api/settings/currencies/{id}` (SettingsController.java:163); `POST /api/settings/currencies` (SettingsController.java:169); `PUT /api/settings/currencies/{id}` (SettingsController.java:175); `PATCH /api/settings/currencies/{id}/status` (SettingsController.java:182); `GET /api/settings/units` (SettingsController.java:189); `GET /api/settings/pos-layout` (SettingsController.java:195); `PUT /api/settings/pos-layout` (SettingsController.java:201); `GET /api/settings/open-tickets` (SettingsController.java:208); `PUT /api/settings/open-tickets` (SettingsController.java:214); `GET /api/settings/pos` (SettingsController.java:221); `PUT /api/settings/pos` (SettingsController.java:227); `GET /api/settings/discount-presets` (SettingsController.java:234); `PUT /api/settings/discount-presets` (SettingsController.java:240); `GET /api/settings/import-templates/{templateType}` (SettingsController.java:247); `GET /api/units` (UnitController.java:30); `GET /api/units/{id}` (UnitController.java:40); `POST /api/units` (UnitController.java:46); `PUT /api/units/{id}` (UnitController.java:52); `PATCH /api/units/{id}/status` (UnitController.java:58)

### `PERM_STORE_MANAGE`  (MANAGEMENT, Stores)
- Meaning: Create and edit stores (V163); StoreController also accepts roles OWNER/ADMIN
- Flutter: POS Stores & Registers: RegisterAccess.canManageStores (register_access.dart, stores_registers_screen.dart:192)
- Roles: OWNER, SYSTEM_ADMIN
- Backend endpoints (3): `GET /api/stores` (StoreController.java:32); `POST /api/stores` (StoreController.java:49); `PUT /api/stores/{id}` (StoreController.java:55)

### `PERM_ADMIN`  (MANAGEMENT, Users/Roles)
- Meaning: Elevated administrative access; authority PERM_ADMIN is OR'd into 54 expressions
- Flutter: none
- Roles: OWNER, SYSTEM_ADMIN
- Backend endpoints (54): `GET /api/daily-purchases` (DailyPurchaseController.java:37); `GET /api/daily-purchases/summary` (DailyPurchaseController.java:45); `POST /api/daily-purchases` (DailyPurchaseController.java:53); `PUT /api/daily-purchases/{id}` (DailyPurchaseController.java:60); `DELETE /api/daily-purchases/{id}` (DailyPurchaseController.java:67); `GET /api/employees` (EmployeeController.java:25); `GET /api/employees/{id}` (EmployeeController.java:33); `GET /api/employees/{id}/profile` (EmployeeController.java:39); `POST /api/employees` (EmployeeController.java:45); `PUT /api/employees/{id}` (EmployeeController.java:51); `PUT /api/employees/{id}/status` (EmployeeController.java:57); `DELETE /api/employees/{id}` (EmployeeController.java:63); `GET /api/employees/master-data/{type}` (EmployeeController.java:70); `POST /api/employees/master-data/{type}` (EmployeeController.java:76); `GET /api/employee-expenses` (EmployeeController.java:83); `POST /api/employee-expenses` (EmployeeController.java:90); `POST /api/employee-expenses/{id}/approve` (EmployeeController.java:96); `POST /api/employee-expenses/{id}/mark-paid` (EmployeeController.java:102); `GET /api/employee-advances` (EmployeeController.java:108); `GET /api/employee-advances/{id}` (EmployeeController.java:115); `POST /api/employee-advances` (EmployeeController.java:121); `PUT /api/employee-advances/{id}` (EmployeeController.java:127); `POST /api/employee-advances/{id}/payment` (EmployeeController.java:133); `POST /api/employee-advances/{id}/cancel` (EmployeeController.java:139); `GET /api/payroll-runs` (EmployeeController.java:145); `GET /api/payroll-runs/{id}` (EmployeeController.java:151); `POST /api/payroll-runs` (EmployeeController.java:157); `POST /api/payroll-runs/{id}/generate-lines` (EmployeeController.java:163); `PUT /api/payroll-runs/{id}/lines/{lineId}` (EmployeeController.java:169); `POST /api/payroll-runs/{id}/approve` (EmployeeController.java:177); `POST /api/payroll-runs/{id}/mark-paid` (EmployeeController.java:183); `DELETE /api/payroll-runs/{id}` (EmployeeController.java:189); `GET /api/expense-categories` (ExpenseCategoryController.java:29); `POST /api/expense-categories` (ExpenseCategoryController.java:35); `PUT /api/expense-categories/{id}` (ExpenseCategoryController.java:41); `DELETE /api/expense-categories/{id}` (ExpenseCategoryController.java:48); `GET /api/expenses` (ExpenseController.java:33); `GET /api/expenses/summary` (ExpenseController.java:43); `POST /api/expenses` (ExpenseController.java:49); `PUT /api/expenses/{id}` (ExpenseController.java:55); `POST /api/expenses/{id}/approve` (ExpenseController.java:62); `POST /api/expenses/{id}/revert` (ExpenseController.java:68); `DELETE /api/expenses/{id}` (ExpenseController.java:74); `GET /api/other-income-categories` (OtherIncomeCategoryController.java:27); `POST /api/other-income-categories` (OtherIncomeCategoryController.java:33); `PUT /api/other-income-categories/{id}` (OtherIncomeCategoryController.java:39); `DELETE /api/other-income-categories/{id}` (OtherIncomeCategoryController.java:45); `GET /api/other-incomes` (OtherIncomeController.java:29); `GET /api/other-incomes/summary` (OtherIncomeController.java:39); `POST /api/other-incomes` (OtherIncomeController.java:45); `PUT /api/other-incomes/{id}` (OtherIncomeController.java:51); `POST /api/other-incomes/{id}/approve` (OtherIncomeController.java:57); `POST /api/other-incomes/{id}/revert` (OtherIncomeController.java:63); `DELETE /api/other-incomes/{id}` (OtherIncomeController.java:69)

### `PERM_OWNER`  (MANAGEMENT, Users/Roles)
- Meaning: Permission named OWNER (defined; never checked; the ROLE_OWNER role is what is checked)
- Flutter: none
- Roles: OWNER, SYSTEM_ADMIN
- Backend endpoints: **none: never checked by `@PreAuthorize`**

### `PERM_USERS_MANAGE`  (MANAGEMENT, Users/Roles)
- Meaning: Manage user accounts (defined; never checked: user endpoints use hasRole OWNER/ADMIN)
- Flutter: none
- Roles: OWNER, SYSTEM_ADMIN
- Backend endpoints: **none: never checked by `@PreAuthorize`**

### `PERM_EMPLOYEE_MANAGE`  (MANAGEMENT, Users/Roles (employees & payroll))
- Meaning: Manage employees, employee expenses, advances
- Flutter: POS Employees (no UI check)
- Roles: OWNER, MANAGER, SYSTEM_ADMIN
- Backend endpoints (19): `GET /api/employees` (EmployeeController.java:25); `GET /api/employees/{id}` (EmployeeController.java:33); `GET /api/employees/{id}/profile` (EmployeeController.java:39); `POST /api/employees` (EmployeeController.java:45); `PUT /api/employees/{id}` (EmployeeController.java:51); `PUT /api/employees/{id}/status` (EmployeeController.java:57); `DELETE /api/employees/{id}` (EmployeeController.java:63); `GET /api/employees/master-data/{type}` (EmployeeController.java:70); `POST /api/employees/master-data/{type}` (EmployeeController.java:76); `GET /api/employee-expenses` (EmployeeController.java:83); `POST /api/employee-expenses` (EmployeeController.java:90); `POST /api/employee-expenses/{id}/approve` (EmployeeController.java:96); `POST /api/employee-expenses/{id}/mark-paid` (EmployeeController.java:102); `GET /api/employee-advances` (EmployeeController.java:108); `GET /api/employee-advances/{id}` (EmployeeController.java:115); `POST /api/employee-advances` (EmployeeController.java:121); `PUT /api/employee-advances/{id}` (EmployeeController.java:127); `POST /api/employee-advances/{id}/payment` (EmployeeController.java:133); `POST /api/employee-advances/{id}/cancel` (EmployeeController.java:139)

### `PERM_EMPLOYEE_VIEW`  (MANAGEMENT, Users/Roles (employees & payroll))
- Meaning: View employee profiles and balances
- Flutter: POS Employees (no UI check)
- Roles: OWNER, MANAGER, ACCOUNTANT, SYSTEM_ADMIN
- Backend endpoints (7): `GET /api/employees` (EmployeeController.java:25); `GET /api/employees/{id}` (EmployeeController.java:33); `GET /api/employees/{id}/profile` (EmployeeController.java:39); `GET /api/employees/master-data/{type}` (EmployeeController.java:70); `GET /api/employee-expenses` (EmployeeController.java:83); `GET /api/employee-advances` (EmployeeController.java:108); `GET /api/employee-advances/{id}` (EmployeeController.java:115)

### `PERM_PAYROLL_MANAGE`  (MANAGEMENT, Users/Roles (employees & payroll))
- Meaning: Create, approve and pay payroll runs
- Flutter: none
- Roles: OWNER, ACCOUNTANT, SYSTEM_ADMIN
- Backend endpoints (8): `GET /api/payroll-runs` (EmployeeController.java:145); `GET /api/payroll-runs/{id}` (EmployeeController.java:151); `POST /api/payroll-runs` (EmployeeController.java:157); `POST /api/payroll-runs/{id}/generate-lines` (EmployeeController.java:163); `PUT /api/payroll-runs/{id}/lines/{lineId}` (EmployeeController.java:169); `POST /api/payroll-runs/{id}/approve` (EmployeeController.java:177); `POST /api/payroll-runs/{id}/mark-paid` (EmployeeController.java:183); `DELETE /api/payroll-runs/{id}` (EmployeeController.java:189)

### `PERM_PAYROLL_VIEW`  (MANAGEMENT, Users/Roles (employees & payroll))
- Meaning: View payroll runs and lines
- Flutter: none
- Roles: OWNER, MANAGER, ACCOUNTANT, SYSTEM_ADMIN
- Backend endpoints (2): `GET /api/payroll-runs` (EmployeeController.java:145); `GET /api/payroll-runs/{id}` (EmployeeController.java:151)

### `PERM_DINING_SESSION_MANAGE`  (SALE, Kitchen/Orders)
- Meaning: Close a table's dining session
- Flutter: none
- Roles: OWNER, MANAGER, CASHIER, SYSTEM_ADMIN*
- Backend endpoints (5): `GET /api/pos/dining-sessions/active` (DiningSessionController.java:51); `GET /api/pos/dining-sessions/open` (DiningSessionController.java:63); `GET /api/pos/dining-sessions/{id}` (DiningSessionController.java:69); `POST /api/pos/dining-sessions/{id}/move-table` (DiningSessionController.java:79); `POST /api/pos/dining-sessions/{id}/close` (DiningSessionController.java:86)

### `PERM_DINING_SESSION_VIEW`  (SALE, Kitchen/Orders)
- Meaning: View a table's dining session and its orders
- Flutter: none
- Roles: OWNER, MANAGER, CASHIER, SYSTEM_ADMIN*
- Backend endpoints (3): `GET /api/pos/dining-sessions/active` (DiningSessionController.java:51); `GET /api/pos/dining-sessions/open` (DiningSessionController.java:63); `GET /api/pos/dining-sessions/{id}` (DiningSessionController.java:69)

### `PERM_RESERVATION_MANAGE`  (SALE, Kitchen/Orders)
- Meaning: Create/confirm/cancel reservations
- Flutter: none
- Roles: OWNER, MANAGER, CASHIER, SYSTEM_ADMIN*
- Backend endpoints (8): `GET /api/pos/reservations` (ReservationController.java:31); `GET /api/pos/reservations/{id}` (ReservationController.java:40); `POST /api/pos/reservations` (ReservationController.java:46); `POST /api/pos/reservations/{id}/arrive` (ReservationController.java:52); `POST /api/pos/reservations/{id}/seat` (ReservationController.java:58); `POST /api/pos/reservations/{id}/complete` (ReservationController.java:64); `POST /api/pos/reservations/{id}/cancel` (ReservationController.java:70); `POST /api/pos/reservations/{id}/no-show` (ReservationController.java:76)

### `PERM_RESERVATION_VIEW`  (SALE, Kitchen/Orders)
- Meaning: View table reservations
- Flutter: none
- Roles: OWNER, MANAGER, CASHIER, SYSTEM_ADMIN*
- Backend endpoints (2): `GET /api/pos/reservations` (ReservationController.java:31); `GET /api/pos/reservations/{id}` (ReservationController.java:40)

### `PERM_POS_REFUND`  (SALE, Refunds/Voids)
- Meaning: Refund a sale (manager approval is also required above a threshold)
- Flutter: none (refund UI is not role-gated)
- Roles: OWNER, MANAGER, SYSTEM_ADMIN*
- Backend endpoints (1): `POST /api/pos/sales/{id}/refund` (SaleController.java:155)

### `PERM_VOID_SALE`  (SALE, Refunds/Voids)
- Meaning: Void sales (defined; never checked by the backend: voiding is under POS_SALE)
- Flutter: none
- Roles: OWNER, SYSTEM_ADMIN
- Backend endpoints: **none: never checked by `@PreAuthorize`**

### `PERM_PAYMENT_PROCESS`  (SALE, Sales/Checkout)
- Meaning: Process payments (defined; never checked by the backend)
- Flutter: none
- Roles: OWNER, MANAGER, CASHIER, SYSTEM_ADMIN
- Backend endpoints: **none: never checked by `@PreAuthorize`**

### `PERM_POS_SALE`  (SALE, Sales/Checkout)
- Meaning: Create, hold, pay, void, restore, delete sales; open/close own shift; cash events; kitchen tickets; waiter orders; read the product catalog
- Flutter: POS Register/Payment/Held tickets/Receipts, mobile sales, waiter app, kitchen display (no UI check; any signed-in user sees them)
- Roles: OWNER, MANAGER, CASHIER, SYSTEM_ADMIN
- Backend endpoints (81): `GET /api/categories` (CategoryController.java:22); `GET /api/customers` (CustomerController.java:30); `GET /api/customers/search` (CustomerController.java:39); `GET /api/customers/{id}` (CustomerController.java:50); `POST /api/customers` (CustomerController.java:56); `PUT /api/customers/{id}` (CustomerController.java:62); `GET /api/customers/{id}/history` (CustomerController.java:82); `GET /api/customers/{id}/sales` (CustomerController.java:91); `GET /api/delivery-notes` (DeliveryNoteController.java:27); `POST /api/delivery-notes` (DeliveryNoteController.java:33); `PUT /api/delivery-notes/{id}` (DeliveryNoteController.java:39); `PUT /api/delivery-notes/{id}/details` (DeliveryNoteController.java:47); `POST /api/pos/dining-sessions/{id}/pay` (DiningSessionController.java:101); `POST /api/pos/dining-sessions/bill-preview` (DiningSessionController.java:122); `POST /api/pos/dining-sessions/pay-combined` (DiningSessionController.java:129); `POST /api/pos/dining-sessions/credit-combined` (DiningSessionController.java:144); `POST /api/pos/dining-sessions/{id}/credit` (DiningSessionController.java:158); `POST /api/pos/dining-sessions/{id}/send-to-kitchen` (DiningSessionController.java:175); `GET /api/discounts` (DiscountController.java:33); `GET /api/finance/ar-summary` (FinanceController.java:30); `GET /api/pos/kitchen-tickets/{id}` (KitchenTicketController.java:42); `GET /api/pos/kitchen-tickets` (KitchenTicketController.java:55); `POST /api/pos/kitchen-tickets/{id}/start-cooking` (KitchenTicketController.java:65); `POST /api/pos/kitchen-tickets/{id}/finish` (KitchenTicketController.java:71); `POST /api/pos/kitchen-tickets/{id}/cancel` (KitchenTicketController.java:77); `POST /api/pos/kitchen-tickets/{id}/customer-received` (KitchenTicketController.java:89); `GET /api/loyalty/rewards` (LoyaltyController.java:26); `GET /api/loyalty/customers/{customerId}/points` (LoyaltyController.java:44); `GET /api/modifiers/products/{productId}` (ModifierController.java:79); `GET /api/products` (ProductController.java:23); `GET /api/products/pos-catalog` (ProductController.java:39); `GET /api/products/{id}` (ProductController.java:89); `GET /api/recurring-invoices` (RecurringInvoiceController.java:24); `GET /api/recurring-invoices/{id}` (RecurringInvoiceController.java:30); `POST /api/recurring-invoices` (RecurringInvoiceController.java:36); `PUT /api/recurring-invoices/{id}` (RecurringInvoiceController.java:42); `DELETE /api/recurring-invoices/{id}` (RecurringInvoiceController.java:49); `GET /api/registers` (RegisterController.java:27); `POST /api/pos/sales` (SaleController.java:35); `PUT /api/pos/sales/{id}` (SaleController.java:41); `GET /api/pos/sales/{id}` (SaleController.java:47); `POST /api/pos/sales/{id}/hold` (SaleController.java:53); `PUT /api/pos/sales/{id}/hold` (SaleController.java:59); `PUT /api/pos/sales/{id}/resume` (SaleController.java:65); `POST /api/pos/sales/{id}/accept` (SaleController.java:72); `POST /api/pos/sales/{id}/reject` (SaleController.java:79); `GET /api/pos/sales/pending-review-notifications` (SaleController.java:91); `POST /api/pos/sales/{id}/kitchen-ticket` (SaleController.java:98); `GET /api/pos/sales/{id}/kitchen-ticket` (SaleController.java:105); `PUT /api/pos/sales/{id}/void` (SaleController.java:111); `POST /api/pos/sales/{id}/restore` (SaleController.java:120); `DELETE /api/pos/sales/{id}` (SaleController.java:127); `POST /api/pos/sales/{id}/pay` (SaleController.java:136); `POST /api/pos/sales/{id}/credit` (SaleController.java:142); `POST /api/pos/sales/{id}/confirm` (SaleController.java:149); `POST /api/pos/sales/{id}/repayments` (SaleController.java:161); `GET /api/pos/sales/{id}/receipt` (SaleController.java:168); `GET /api/pos/sales/bill/{billNumber}` (SaleController.java:175); `GET /api/pos/sales/combined-bill/{combinedBillNumber}` (SaleController.java:182); `GET /api/pos/sales/{id}/invoice.pdf` (SaleController.java:188); `POST /api/pos/sales/{id}/email` (SaleController.java:195); `GET /api/pos/sales/active-shift` (SaleController.java:210); `GET /api/pos/sales/awaiting-kitchen` (SaleController.java:225); `GET /api/pos/sales` (SaleController.java:231); `GET /api/shifts/current` (ShiftController.java:32); `POST /api/shifts/open` (ShiftController.java:44); `POST /api/shifts/{id}/close` (ShiftController.java:50); `GET /api/shifts/{id}/close-precheck` (ShiftController.java:57); `GET /api/shifts/active` (ShiftController.java:65); `GET /api/shifts/{id}/cash-events` (ShiftController.java:92); `POST /api/shifts/{id}/cash-events` (ShiftController.java:101); `GET /api/stores` (StoreController.java:32); `GET /api/tables` (TableController.java:23); `GET /api/tables/active` (TableController.java:29); `GET /api/tables/stats` (TableController.java:35); `GET /api/units` (UnitController.java:30); `POST /api/pos/waiter-orders` (WaiterOrderController.java:37); `GET /api/shifts/x-report/current` (XReportController.java:25); `GET /api/shifts/{id}/x-report` (XReportController.java:32); `GET /api/shifts/{id}/z-report` (ZReportController.java:29); `GET /api/shifts/z-report/history` (ZReportController.java:40)

### `PERM_HELD_TICKET_RELEASE`  (BOTH, Kitchen/Orders)
- Meaning: Force-release a stuck in-progress held ticket
- Flutter: POS open_ticket_page.dart:329-339 (roles OWNER/MANAGER/ADMIN, not the permission)
- Roles: OWNER, MANAGER, SYSTEM_ADMIN*
- Backend endpoints (1): `POST /{id}/release` (HeldTicketController.java:83)

### `PERM_CUSTOMER_MANAGE`  (BOTH, Sales/Checkout (customers))
- Meaning: Create/edit customers, credit; used at the till to attach a customer
- Flutter: POS+mobile Customers (no UI check)
- Roles: OWNER, MANAGER, CASHIER, SYSTEM_ADMIN
- Backend endpoints (12): `GET /api/customers` (CustomerController.java:30); `GET /api/customers/search` (CustomerController.java:39); `GET /api/customers/{id}` (CustomerController.java:50); `POST /api/customers` (CustomerController.java:56); `PUT /api/customers/{id}` (CustomerController.java:62); `DELETE /api/customers/{id}` (CustomerController.java:69); `GET /api/customers/{id}/history` (CustomerController.java:82); `GET /api/customers/{id}/sales` (CustomerController.java:91); `GET /api/delivery-notes` (DeliveryNoteController.java:27); `GET /api/finance/ar-summary` (FinanceController.java:30); `GET /api/loyalty/rewards` (LoyaltyController.java:26); `GET /api/loyalty/customers/{customerId}/points` (LoyaltyController.java:44)

### `PERM_CUSTOMER_VIEW`  (BOTH, Sales/Checkout (customers))
- Meaning: View customer records (defined; never checked; no migration grants it)
- Flutter: none
- Roles: SYSTEM_ADMIN, OWNER*
- Backend endpoints: **none: never checked by `@PreAuthorize`**

### `PERM_SHIFT_MANAGE`  (BOTH, Shifts/Cash drawer)
- Meaning: Manage any shift: list/history, approve or reject variance, cash events; also OR'd with POS_SALE for open/close
- Flutter: POS ShiftAccess (shift_access.dart: approvals, Force Close in shift_screen.dart:98-100,122,150 and shift_history_screen.dart:177), RegisterAccess (register_device_screen.dart:46, stores_registers_screen.dart:191)
- Roles: OWNER, MANAGER, SYSTEM_ADMIN
- Backend endpoints (22): `GET /api/devices` (DeviceController.java:26); `PUT /api/devices/{id}/register` (DeviceController.java:38); `DELETE /api/devices/{id}/register` (DeviceController.java:45); `GET /api/registers` (RegisterController.java:27); `POST /api/registers` (RegisterController.java:33); `PUT /api/registers/{id}` (RegisterController.java:39); `GET /api/shifts` (ShiftController.java:26); `GET /api/shifts/history` (ShiftController.java:38); `POST /api/shifts/open` (ShiftController.java:44); `POST /api/shifts/{id}/close` (ShiftController.java:50); `GET /api/shifts/{id}/close-precheck` (ShiftController.java:57); `GET /api/shifts/active` (ShiftController.java:65); `GET /api/shifts/pending-approval` (ShiftController.java:72); `POST /api/shifts/{id}/reject-variance` (ShiftController.java:78); `POST /api/shifts/{id}/approve-variance` (ShiftController.java:85); `GET /api/shifts/{id}/cash-events` (ShiftController.java:92); `POST /api/shifts/{id}/cash-events` (ShiftController.java:101); `GET /api/stores` (StoreController.java:32); `GET /api/shifts/x-report/current` (XReportController.java:25); `GET /api/shifts/{id}/x-report` (XReportController.java:32); `GET /api/shifts/{id}/z-report` (ZReportController.java:29); `GET /api/shifts/z-report/history` (ZReportController.java:40)

### Authority checked but not defined

- `PERM_EXPENSE_VIEW`: 2 use(s): `GET /api/expenses` (ExpenseController.java:33); `GET /api/expenses/summary` (ExpenseController.java:43) : no migration creates it, so only the role branch of those expressions can ever pass

## 6. Role-only guards and unguarded endpoints

### Endpoints guarded only by role names (no permission in the expression)

- **CartController**: `hasAnyRole('CASHIER', 'MANAGER', 'OWNER')`: POST /api/carts (CartController.java:32); GET /api/carts/{cartId} (CartController.java:47); POST /api/carts/{cartId}/items (CartController.java:61); PUT /api/carts/{cartId}/items/{itemId} (CartController.java:78); PATCH /api/carts/{cartId}/items/{itemId} (CartController.java:97); DELETE /api/carts/{cartId}/items/{itemId} (CartController.java:114); DELETE /api/carts/{cartId} (CartController.java:129); POST /api/carts/{cartId}/checkout (CartController.java:142)
- **CreditCollectionController**: `hasAnyRole('CASHIER', 'MANAGER', 'OWNER')`: POST /api/customers/{customerId}/collections/preview (CreditCollectionController.java:23); POST /api/customers/{customerId}/collections (CreditCollectionController.java:31)
- **CustomerController**: `hasAnyRole('CASHIER', 'MANAGER', 'OWNER', 'ACCOUNTANT')`: GET /api/customers/{id}/credit-ledger (CustomerController.java:97); GET /api/customers/{id}/adjustments (CustomerController.java:119)
- **CustomerController**: `hasAnyRole('MANAGER', 'OWNER')`: POST /api/customers/{id}/repayments (CustomerController.java:75)
- **CustomerController**: `hasAnyRole('MANAGER', 'OWNER', 'ACCOUNTANT')`: POST /api/customers/{id}/opening-balance (CustomerController.java:103); POST /api/customers/{id}/adjustments (CustomerController.java:111)
- **OrderAuditLogController**: `hasRole('OWNER') or hasRole('MANAGER')`: GET /api/pos/order-audit-log (OrderAuditLogController.java:30)
- **OwnerReportController**: `hasRole('OWNER')`: GET /api/owner/eod (OwnerReportController.java:24); POST /api/owner/eod/run (OwnerReportController.java:31); GET /api/owner/aging-summary (OwnerReportController.java:41); GET /api/owner/customer-credit (OwnerReportController.java:48)
- **PaymentController**: `hasAnyRole('CASHIER', 'MANAGER')`: POST / (PaymentController.java:43); POST /{id}/process (PaymentController.java:135)
- **PaymentController**: `hasAnyRole('MANAGER', 'OWNER')`: PUT /{id} (PaymentController.java:72); DELETE /{id} (PaymentController.java:87); POST /{id}/refund (PaymentController.java:156); GET /daily (PaymentController.java:191)
- **PaymentMethodController**: `hasAnyRole('OWNER', 'MANAGER', 'ADMIN')`: GET /api/payment-methods (PaymentMethodController.java:33)
- **PermissionController**: `hasRole('ADMIN') or hasRole('OWNER')`: GET /api/permissions (PermissionController.java:23)
- **RecurringInvoiceController**: `hasRole('OWNER') or hasRole('ADMIN')`: POST /api/recurring-invoices/generate-now (RecurringInvoiceController.java:56)
- **RoleController**: `hasRole('ADMIN') or hasRole('OWNER')`: GET /api/roles (RoleController.java:27); GET /api/roles/{id}/permissions (RoleController.java:33); PUT /api/roles/{id}/permissions (RoleController.java:40); PUT /api/roles/{id}/permissions/grant-all (RoleController.java:54); PUT /api/roles/permissions/grant-all (RoleController.java:64)
- **SaleController**: `hasRole('OWNER') or hasRole('ADMIN')`: POST /api/pos/sales/maintenance/migrate-legacy-confirmed-holds (SaleController.java:242)
- **UserController**: `hasRole('ADMIN') or hasRole('OWNER')`: POST /api/users (UserController.java:32); PUT /api/users/{id}/status (UserController.java:38); GET /api/users/{id}/stores (UserController.java:54); PUT /api/users/{id}/stores/{storeId} (UserController.java:60); DELETE /api/users/{id}/stores/{storeId} (UserController.java:66)

### Endpoints with no `@PreAuthorize` (40): reachable by every signed-in user unless permitAll

- `POST /auth/login` (AuthAliasController.java:21) : public by SecurityConfig permitAll
- `POST /auth/request-reset` (AuthAliasController.java:26) : public by SecurityConfig permitAll
- `POST /auth/reset` (AuthAliasController.java:32) : public by SecurityConfig permitAll
- `POST /auth/change-password` (AuthAliasController.java:37) : public by SecurityConfig permitAll
- `POST /api/auth/login` (AuthController.java:21) : public by SecurityConfig permitAll
- `POST /api/auth/request-reset` (AuthController.java:26) : public by SecurityConfig permitAll
- `POST /api/auth/reset` (AuthController.java:32) : public by SecurityConfig permitAll
- `POST /api/auth/change-password` (AuthController.java:37) : public by SecurityConfig permitAll
- `GET /` (HeldTicketController.java:29) : authenticated users only; no role or permission
- `GET /{id}` (HeldTicketController.java:37) : authenticated users only; no role or permission
- `POST /` (HeldTicketController.java:42) : authenticated users only; no role or permission
- `PATCH /{id}` (HeldTicketController.java:47) : authenticated users only; no role or permission
- `POST /{id}/split` (HeldTicketController.java:54) : authenticated users only; no role or permission
- `POST /merge` (HeldTicketController.java:59) : authenticated users only; no role or permission
- `POST /{id}/move` (HeldTicketController.java:64) : authenticated users only; no role or permission
- `POST /{id}/assign` (HeldTicketController.java:69) : authenticated users only; no role or permission
- `DELETE /{id}` (HeldTicketController.java:76) : authenticated users only; no role or permission
- `GET /` (PaymentController.java:25) : authenticated users only; no role or permission
- `GET /{id}` (PaymentController.java:59) : authenticated users only; no role or permission
- `GET /cart/{cartId}` (PaymentController.java:104) : authenticated users only; no role or permission
- `GET /{id}/status` (PaymentController.java:119) : authenticated users only; no role or permission
- `GET /customer/{customerId}` (PaymentController.java:174) : authenticated users only; no role or permission
- `GET /` (PredefinedTicketController.java:29) : authenticated users only; no role or permission
- `POST /` (PredefinedTicketController.java:36) : authenticated users only; no role or permission
- `PUT /{id}` (PredefinedTicketController.java:42) : authenticated users only; no role or permission
- `DELETE /{id}` (PredefinedTicketController.java:49) : authenticated users only; no role or permission
- `GET /occupancy` (PredefinedTicketController.java:54) : authenticated users only; no role or permission
- `GET /api/public/qr/tables/{token}` (QrMenuController.java:26) : public by SecurityConfig permitAll
- `GET /api/public/qr/categories` (QrMenuController.java:31) : public by SecurityConfig permitAll
- `GET /api/public/qr/products` (QrMenuController.java:36) : public by SecurityConfig permitAll
- `POST /api/public/qr/orders` (QrMenuController.java:46) : public by SecurityConfig permitAll
- `GET /api/public/qr/orders/{saleId}` (QrMenuController.java:51) : public by SecurityConfig permitAll
- `POST /api/pos/sales/estimates` (SaleController.java:251) : authenticated users only; no role or permission
- `GET /api/pos/sales/estimates` (SaleController.java:257) : authenticated users only; no role or permission
- `POST /api/pos/sales/{id}/send-estimate` (SaleController.java:264) : authenticated users only; no role or permission
- `POST /api/pos/sales/{id}/accept-estimate` (SaleController.java:270) : authenticated users only; no role or permission
- `POST /api/pos/sales/{id}/decline-estimate` (SaleController.java:276) : authenticated users only; no role or permission
- `POST /api/pos/sales/{id}/convert-from-estimate` (SaleController.java:283) : authenticated users only; no role or permission
- `GET /api/pos/sales/{id}/estimate.pdf` (SaleController.java:289) : authenticated users only; no role or permission
- `GET /api/settings/public` (SettingsController.java:61) : public by SecurityConfig permitAll

### `isAuthenticated()` / `permitAll` expressions

- `GET /api/devices/current` (DeviceController.java:32), `POST /api/media/upload` (MediaController.java:27), `GET /api/settings/business|invoice|general|currencies` (SettingsController.java:38,50,67,153), `GET /api/users/me/stores` (UserController.java:48); `GET /api/payment-methods/active` is `permitAll` in the annotation (PaymentMethodController.java:23) but the HTTP layer still requires a token.

## 7. Gaps and risks (file:line)

- **[HIGH]** Sensitive sale actions are all under POS_SALE: void, restore, delete, pay, credit and cash events. A cashier can void or delete a sale and add cash events; `VOID_SALE` and `PAYMENT_PROCESS` exist but are never checked. *Evidence:* `SaleController.java:111,120,127,136,142`; `ShiftController.java:101`; seed `V2__seed.sql:17-18`. (Restoring a voided order and large/non-cash/full refunds do require a typed manager password: `SaleService.java:741-755`, `2179-2190`.)
- **[HIGH]** Price override and discounts have no permission or limit: a client-supplied `unitPrice` is "authoritative, including 0", and line/invoice discounts are accepted as sent. *Evidence:* `SaleService.java:3613-3617` (resolveUnitPrice), `SaleService.java:223` (lineDiscount), `SaleDtos.java:17-18,39`.
- **[HIGH]** Product cost is returned to everyone who can read products (CASHIER via POS_SALE): `cost` is a plain field in the product response and nothing masks it. *Evidence:* `ProductDtos.java:136`; `ProductController.java:22` (search allows PERM_POS_SALE), `ProductController.java:37-38` (pos-catalog).
- **[HIGH]** Owner can grant every permission to every role with one call, and edit any role including OWNER/CASHIER, from the Roles screen. *Evidence:* `RoleController.java:40,54,64` (PUT permissions, grant-all, grant-all for all roles).
- **[HIGH]** Dev switches that remove authorization are enabled in the checked-in profiles: `disable-auth` makes every request an OWNER with no token; `permit-all` grants all permissions to any authenticated user. *Evidence:* `application-local.yml:5,7`; `application-dev.yml:12`; `SecurityConfig.java:67-84`; `JwtAuthFilter.java:67-72`.
- **[MEDIUM]** Unguarded endpoints (authenticated users only): held tickets (list, read, create, edit, split, merge, move, assign, delete), payment reads (any payment by id, by cart, by customer, list), predefined tickets, and sales estimates (create, list, send, accept, decline, convert, pdf). *Evidence:* `HeldTicketController.java:29-76`; `PaymentController.java:25,59,104,119,174`; `PredefinedTicketController.java:29-54`; `SaleController.java:251-289`.
- **[MEDIUM]** `ADMIN` role does not exist but is relied on 132 times; grants to it are no-ops; SYSTEM_ADMIN is refused by every `hasRole` guard (it can manage no roles, users or memberships through the API). *Evidence:* `V2__seed.sql:5-9`; `V95__add_system_admin_user.sql:2-3`; `V92`, `V146`, `V163` grants; `RoleController.java:27`; `UserController.java:32`.
- **[MEDIUM]** Seven seeded permissions are never checked (USERS_MANAGE, INVENTORY_ADJUST, PAYMENT_PROCESS, VOID_SALE, REPORT_VIEW, OWNER, CUSTOMER_VIEW), and CUSTOMER_VIEW is granted to nobody; granting them on the Roles screen changes nothing. `PERM_EXPENSE_VIEW` is checked but defined nowhere. *Evidence:* `V2__seed.sql:8-18`; `V75__add_expense_and_admin_permissions.sql:2-10`; `ExpenseController.java:21`.
- **[MEDIUM]** Flutter shows management menus to every user (Inventory, Items, Employees, Roles, Settings...); only Discounts and Order Audit Log are role-gated, and by role name not permission, so a user granted DISCOUNT_MANAGE alone does not see the Discounts entry although the backend would allow it. *Evidence:* `_pos_drawer.dart:155,198`; `more_page.dart:82-83`; `DiscountController.java:26-27`.
- **[MEDIUM]** Role names are hard-coded in several guards, so permissions edited on the Roles screen do not reach them: payments (`hasAnyRole(CASHIER, MANAGER)` excludes OWNER from creating or processing a payment), carts (CASHIER, MANAGER, OWNER), owner reports (OWNER only), audit log. *Evidence:* `PaymentController.java:43,135`; `CartController.java:32-142`; `OwnerReportController.java:24-48`; `OrderAuditLogController.java:30`.
- **[LOW]** Any signed-in user can upload media and read business/invoice/general settings and currencies. *Evidence:* `MediaController.java:27`; `SettingsController.java:38,50,67,153`.
- **[LOW]** No server-side "open cash drawer" action was found (no endpoint, no audit event for it); I did not locate the app code that kicks a physical drawer, so whether it is permissioned or logged is unverified. Cash in/out is recorded as shift cash events (`ShiftController.java:92,101`), allowed to POS_SALE or SHIFT_MANAGE. *Evidence:* no endpoint found by name search in `controller/`.
- **[LOW]** Waiter and kitchen apps carry no role or permission code; kitchen actions (start cooking, finish) and waiter orders are available to any user holding POS_SALE. *Evidence:* `KitchenTicketController.java:22`; `WaiterOrderController.java:19`.

## 8. Not verified

- The running database may differ from the migrations (the Roles screen showed OWNER 33 before V163 where the migrations give 32).
- Endpoint lists come from reading controller annotations; service-level checks beyond those named above were not enumerated.
- Flutter lists cover the POS and mobile apps in full for permission/role strings; other screens were not exercised.

