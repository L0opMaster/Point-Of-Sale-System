# pos_core_commons

The helpers the four KAKNNEA staff apps used to copy into each other (`frontend-flutter-pos`, `frontend_flutter_mobile_app`,
`frontend_flutter_waiter_order`, `frontend_flutter_displayscreen_kitchen`). Each app depends on it by path:

```yaml
dependencies:
  pos_core_commons:
    path: ../packages/pos_core_commons
```

| Library | What it holds | Who uses it |
| --- | --- | --- |
| `TerminalIdStore` | the device's persistent terminal id (`POS-…`, `MOBILE-…`, `WAITER-…`, `KITCHEN-…`) | all four apps, through their own one-line `TerminalIdService` |
| `isJwtExpired` | fail-safe JWT `exp` check | all four apps |
| `PermissionNames` | `PERM_` prefix normalisation and any-of checks on the permission names the server sent | POS, mobile |
| `StoreScopeRules` | which read requests carry the active `storeId`, and which may be read for every store together | POS, mobile |
| `DeviceSecretHeader` | the header an enrolled device sends its device secret in (`X-Device-Secret`) | POS, mobile, waiter, kitchen |
| `DialogHeader` / `HeaderedAlertDialog` | shared modal dialog title bar with close affordance | POS, mobile, admin web |

Each app keeps what is really its own: its terminal id prefix, its list of store-scoped endpoints, its `User` model and Riverpod
providers. Run the package's tests with `flutter test` in this folder.
