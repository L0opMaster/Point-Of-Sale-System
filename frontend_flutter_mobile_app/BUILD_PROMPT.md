# Build prompt: KAKNNEA POS for phones (frontend_flutter_mobile_app)

Paste everything below the line into a new Claude Code session opened at the repo root.

---

## Goal

Build `MenaLeabTest/frontend_flutter_mobile_app` into a phone version of the POS app in `MenaLeabTest/frontend-flutter-pos`. It must talk to the same backend (`MenaLeabTest/backend-spring-boot`), and print receipts and ticket slips to **Bluetooth** and **Wi-Fi (network)** thermal printers. Phone targets: Android and iOS.

## Current state (verified)

- `frontend_flutter_mobile_app` is the empty `flutter create` template: one 122-line `lib/main.dart`, a `pubspec.yaml` with only `cupertino_icons`, and no assets, l10n or Android permissions.
- `frontend-flutter-pos` is about 78,000 lines. It is a **desktop-shaped** UI. `pos_screen.dart` is a wide `Row` with a product grid on the left and a fixed `CartPanel` on the right, and it has almost no responsive logic.
- `frontend_flutter_waiter_order` already is a phone-sized app on the same backend, with its own `core/` and `features/auth` + `features/waiter`. Read it for phone layout patterns before designing screens.

## What can be copied as is (platform neutral)

Copy these into the mobile app, keeping the same relative paths where sensible, and rename the package import from `frontend_flutter_pos` to `frontend_flutter_mobile_app`:

- `lib/core/**`: `api_service.dart` (Dio, JWT interceptor), `auth_service.dart`, `app_config.dart`, `pos_theme.dart`, the providers (auth, company, currency, language, theme, connectivity, exchange rate), and `utils/*` (bilingual, khmer_text, money, tax_calculator, receipt_date_format, print_khmer_boost, print_perf).
- `lib/l10n/**` with `l10n.yaml`, and `flutter: generate: true`.
- `assets/fonts` (NotoSans, NotoSansKhmer). Khmer text depends on these both in the UI and in the printed bitmap.
- Models and services under `lib/pos/**` and `lib/features/*/{models,services,providers}`.
- All of `lib/features/pos/services/printing/**` except the Windows files (see below).

## What must change for a phone

1. **Screens must be redesigned, not copied.** Use a phone layout: bottom navigation or a drawer, a single column, and the cart as a bottom sheet or its own page. Build the main flows first:
   login, shift open/close, product browse and search, cart, tables and held tickets, payment, receipts and reprint, Settings → Printers.
   Management screens (inventory, reports, employees, roles, etc.) come after the core flows. Port them too, in the later stages.
2. **Remove desktop-only code.** Do not copy `windows_raw_printer_transport.dart`, `windows_raw_spooler_*.dart`, `windows_dialog_foreground_io.dart`, `windows_receipt_fit.dart` or `PrinterTransportType.windowsRaw`. Do not add the `win32` and `ffi` dependencies. Also leave out `PrinterTransportType.usb` and `flutter_pos_printer_platform_image_3` unless USB-OTG printing is wanted. Phones should offer only Bluetooth, Wi-Fi and (optionally) the system PDF printer.
3. **Printer settings UI** (a phone version of the printer section in `settings_modules_screen.dart`):
   - Bluetooth: ask for permission, list paired printers (`BluetoothPrinterTransport.pairedDevices()`), select one, and store its MAC address.
   - Wi-Fi: enter an IP address and a port (default 9100) with a "Test connection" button. `NetworkPrinterTransport` is a raw TCP socket.
   - Paper width: 58mm or 80mm.
   - A "Print test" button that uses the real receipt builder.
   - Keep `PrinterConfig` JSON persistence in `shared_preferences`.
4. **Android setup** (the manifest is currently empty of these):
   - `INTERNET`, `CAMERA` (if scanning), `BLUETOOTH_CONNECT`, `BLUETOOTH_SCAN`, and legacy `BLUETOOTH`/`BLUETOOTH_ADMIN` with `android:maxSdkVersion="30"`.
   - `ACCESS_FINE_LOCATION` only if the Bluetooth plugin needs it on Android 11 and below.
   - `android:usesCleartextTraffic="true"` if the backend is plain HTTP on the LAN, as in the POS app.
   - `minSdk` set high enough for the Bluetooth plugin (check its requirement).
5. **iOS:** classic Bluetooth SPP printers do not work on iOS. Add `NSBluetoothAlwaysUsageDescription` and `NSLocalNetworkUsageDescription` to `Info.plist`, and make Wi-Fi the iOS printing path. Show a clear message if the user picks Bluetooth on iOS.
6. **Backend address.** `AppConfig.baseUrl` is hardcoded to a LAN IP. Make it a setting the user can change in the app (and keep the `--dart-define=API_BASE_URL` override), since a phone cannot reach `localhost`.
7. **Pairing QR scan** (`pairing_qr_scan_screen.dart`) and `mobile_scanner` already exist in the POS app. Reuse them for scanning barcodes with the phone camera.
8. **Reports saved as A4 PDF.** Every report screen must be able to save or share its report as an A4 PDF on the phone. Reuse `lib/core/services/printing/a4_report_pdf.dart` (the POS app's A4 report builder, with Khmer font support) and copy it with the other `core` files. Use the `printing` package: `Printing.sharePdf` for save/share, and `Printing.layoutPdf` to send it to a normal (non-thermal) printer. Do not send A4 reports through the thermal ESC/POS path. Check on a phone that Khmer text renders in the PDF and that wide tables are not cut off.

## Printing: rules that must not be broken

These fixes came from real garbled and misaligned prints. Copy the printing folder as a unit and keep these behaviours:

- **Khmer and ticket slips are printed as a rasterized image (`GS v 0`)** built by `EscPosReceiptBuilder` + `ReceiptBitmapRenderer`. This needs a mounted `BuildContext`, so printing must run while a screen is alive.
- **Bluetooth writes** must be a single `PrintBluetoothThermal.writeBytes(bytes)` call. Do not split the data into chunks yourself. The plugin prepends a `"\n"` byte to every call, and chunking corrupts the raster stream. See the comment in `bluetooth_printer_transport.dart`.
- **Wi-Fi writes** use `writePaced` (4096-byte chunks aligned to raster rows, 50 ms pause) and `drain()` before closing the socket.
- Always run `ensurePrinterPermission` before connecting (Android 12+ Bluetooth permissions).
- Serialize print jobs through `ThermalPrinterService._serialized`. Two overlapping jobs garble the output.
- Keep the 58mm = 384 dots and 80mm = 576 dots mapping.
- **Known open issues** (unconfirmed, being tested on a ZKP8008 printer): `kReverseFeedDots` (`ESC j`) in `escpos_receipt_builder.dart` may garble some printers. Make it a setting that defaults to 0 on mobile, so a phone user can turn it on only if their printer supports it. Also, an English-mode ticket slip printed without a Qty column; see `print_service.dart` `_ticketSlipPageContent`, which was patched but not yet verified on hardware.

## Dependencies to add to the mobile `pubspec.yaml`

`flutter_localizations` (sdk), `flutter_riverpod`, `dio`, `connectivity_plus`, `shared_preferences`, `intl`, `uuid`, `collection`, `equatable`, `flutter_svg`, `cached_network_image`, `qr_flutter`, `mobile_scanner`, `image_picker`, `image`, `esc_pos_utils_plus`, `print_bluetooth_thermal`, `permission_handler`, `pdf`, `printing` (system PDF fallback), `web_socket_channel` (live order events), `audioplayers` (order chime). Dev: `build_runner`, `json_serializable`, `flutter_lints`. Copy the `fonts:` section and `generate: true` from the POS `pubspec.yaml`. Do **not** add `win32`, `ffi`, `sqflite` (no offline mode) or the USB printer plugin.

## How to work

1. Read `frontend-flutter-pos/ARCHITECTURE.md`, `frontend_flutter_waiter_order/lib`, and `frontend-flutter-pos/lib/features/pos/services/printing/*` first.
2. Plan in stages and stop after each for review: (a) project setup, copy of core, l10n, fonts and Android permissions; (b) login and shift; (c) catalog, cart and held tickets; (d) payment and receipts; (e) printer settings and Bluetooth/Wi-Fi printing; (f) remaining screens.
3. After each stage run `flutter analyze` and `flutter test`, and report any failure plainly. Do not claim printing works until it has been tested on a real Bluetooth printer and a real Wi-Fi printer. Say which printer model was used.
4. Do not edit `frontend-flutter-pos` or the backend unless a change is required and you say so first.
5. Do not commit anything unless asked.

## Decisions already made (do not ask again)

- **Printers:** model unknown, either 58mm or 80mm. Support both and let the user pick the width in Settings. Never hardcode one.
- **Scope:** a full cashier app that does what the desktop POS does, not an order-taking-only app. Port every POS flow (stage f is required, not optional). Management screens (inventory, reports, employees, roles, etc.) should use phone-friendly layouts.
- **Platforms:** Android and iOS. Bluetooth printing is Android only (classic SPP does not work on iOS), so on iOS Wi-Fi is the thermal-printing path, plus the system PDF printer as a fallback.
- **Offline:** not needed. Do not port the offline held-order queue, `sqflite`, or offline sync.

## Remaining question

- Which printer should I test with first (model and connection)? If none is available, say so in the report instead of claiming printing works.
