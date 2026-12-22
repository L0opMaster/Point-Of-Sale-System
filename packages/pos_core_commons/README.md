# pos_core_commons

Shared Flutter helpers used across the five KAKNNEA staff apps (`admin_panel_flutter_web`, `frontend-flutter-pos`, `frontend_flutter_mobile_app`, `frontend_flutter_waiter_order`, `frontend_flutter_displayscreen_kitchen`). Each app depends on it by path:

```yaml
dependencies:
  pos_core_commons:
    path: ../packages/pos_core_commons
```

| Library | What it holds |
| --- | --- |
| `ClientAppIdentity` | `X-Client-App` header identifiers (`ADMIN_WEB`, `POS_DESKTOP`, `MOBILE_POS`, `WAITER_APP`, `KITCHEN_DISPLAY`, etc.) |
| `DeviceSecretHeader` | the header an enrolled device sends its device secret in (`X-Device-Secret`) |
| `DialogHeader` / `HeaderedAlertDialog` | shared modal dialog title bar with close affordance |
| `FeatureGate` / `ModuleKeys` | 11 vendor-controlled module keys (`FeatureModuleService` mirror) and `moduleForRoute` gating helper |
| `isJwtExpired` | fail-safe JWT `exp` check |
| `PagedResult` | standardized `PageResponse<T>` / Spring `Page<T>` / legacy list parser |
| `PermissionNames` | `PERM_` prefix normalisation and any-of checks on the permission names the server sent |
| `StoreScopeRules` | which read requests carry the active `storeId`, and which may be read for every store together |
| `TerminalIdStore` | the device's persistent terminal id (`POS-…`, `MOBILE-…`, `WAITER-…`, `KITCHEN-…`) and UUID v4 generator |

Each app keeps what is really its own: its terminal id prefix, its list of store-scoped endpoints, its `User` model and Riverpod providers. Run the package's tests with `flutter test` in this folder.
