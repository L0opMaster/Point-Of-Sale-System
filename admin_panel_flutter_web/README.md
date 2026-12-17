# admin_panel_flutter_web

The KAKNNEA back-office admin panel, built with Flutter Web. It replaces the retired Angular panel (`admin-panel-angular`).

## Signing in without a device

Every staff app signs in as a device and sends a `terminalId`. The backend refuses a sign-in without one (`400 TERMINAL_ID_REQUIRED`,
`ClientIdentityPolicy`). The admin panel has no device, so it declares itself the web client instead:

- `X-Client: web` on every request (`lib/core/api/web_client_interceptor.dart`)
- `clientType: web` in the login body (`lib/core/auth/auth_service.dart`)

## Session

The token and the signed-in user are saved in the browser (`shared_preferences`, i.e. localStorage; approved by the Principal
Engineer) and restored when the panel starts, so a reload (F5) keeps the user signed in. An expired token is forgotten, the
permissions are refreshed from `GET /api/auth/me` after a restore, and a 401 from the server signs the panel out.

## Layout

- `lib/features/shell/`: the web shell. A permanent left menu built from `NavRegistry` (the POS's Phase H registry format, same four
  sections), shrinking to an icon rail below 1100 px; the App Bar holds the page title, the store switcher and the user menu.
- `lib/features/dashboard/`: the Dashboard ported from the POS. Top management lands on the Global Dashboard ("All stores") and
  can pick one store in the App Bar; everyone else sees their own store. Pages not ported yet show a placeholder.

## Desktop data views

Ported lists follow one pattern (first: the Employee List, `lib/features/employees/`):

- `DataView` (`lib/core/widgets/data_view.dart`): a toolbar (search and filters left, actions right) above a full-width body;
  `DataViewMessage` for empty and failed states.
- A `PaginatedDataTable` with sortable columns, checkbox selection only for a user who may act on the rows, and columns that
  need their own right (salary) hidden without it.
- The store filter (`lib/core/stores/store_filter.dart`) is the panel's store: it follows the App Bar switcher and moves it.
  A list may add its own extra choice ("No store"). Branch managers get neither the filter nor the Store column.

## Desktop forms

Ported forms follow one pattern (the Employee form, the role page):

- `FormPage` (`lib/core/widgets/form_page.dart`): a header (back to the list, title, Cancel, Save) over a main pane and a side pane
  that sit side by side on a wide screen; `FormSection` cards and `FieldGrid` (two fields per row).
- A form is a page of the shell (`NavRegistry.formPages`, opened with `openForm`), so the menu stays and highlights its list.
- `StoreAssignmentField` (`lib/features/access/`) enforces the Top Management rule itself: a dropdown with "All stores" for top
  management, a locked field naming their own store for a branch manager.
- The permission tree (`lib/features/access/permission_tree.dart`) is generated from the POS's, with its English labels; the
  `PermissionTreeEditor` lays a menu's screens (each with its actions) out in up to three columns.
- Roles: "New role" (`POST /api/roles`, ROLES_CREATE and the all-stores scope) creates one and opens its permissions; "Grant all"
  shows only to a holder of ROLES_GRANT_ALL or an OWNER (`UserAccess.canGrantAll`). The Permission Catalog groups every permission
  by menu; the Role Audit History lists who changed which role or user role, and why.

## Inventory & Catalog

Items (with the item form), categories, modifiers, stock levels, stock counts, suppliers, purchase orders and transfers
(`lib/features/catalog/`, `lib/features/inventory/`). The store each page reads or writes is decided in
`lib/features/inventory/inventory_scope.dart`:

- Lists: top management read the App Bar's store, or every store on "All stores" (`allStores=true` where the endpoint knows
  it); a branch manager sends no store and the server answers with their own.
- One-store writes (a count, a new purchase order, a transfer's source, a new item's opening stock): the App Bar's store for
  top management (on "All stores" the page asks for one); a branch manager's own store, picked among theirs when they have several.
- Opening stock on a new item needs INV_ADJUSTMENTS_STOCK_IN (or the older INVENTORY_ADJUST): the same rule as the server's
  `ProductController#mayWriteOpeningStock`.

Known backend gap (found live, not fixable from the panel): `GET /api/inventory/stocks` and `/api/inventory/counts` with an
explicit `storeId` go through `StoreAccessService.requireStoreAccess`, which accepts a store membership or a bound device but
not the all-stores scope. A top-management account with no `user_stores` rows gets 403 there after picking one store (every
store still works). Giving the account its memberships, or a backend fix, removes it.

## Running locally

```sh
flutter run -d chrome --web-port 3000 --dart-define=API_BASE_URL=http://localhost:8081
```

The backend only answers browsers from the origins in `app.cors.allowed-origins` (`CORS_ALLOWED_ORIGINS`); port 3000 is in the default list
(and any `http://localhost:<port>` matches its development patterns). `CorsWebPanelIntegrationTest` in the backend pins this: the
preflight of the login (`X-Client`) and of authenticated reads (`Authorization`) from `http://localhost:3000`, with credentials.

A release build is checked against a live server the same way:

```sh
flutter build web --dart-define=API_BASE_URL=http://localhost:8081
python3 -m http.server 3000 --bind 127.0.0.1 --directory build/web
```

## Shared code

Depends on `../packages/pos_core_commons` (JWT expiry, permission names) like the other KAKNNEA Flutter apps.
