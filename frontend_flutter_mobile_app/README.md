# KAKNNEA POS (phone app)

The phone version of the KAKNNEA POS (`../frontend-flutter-pos` is the desktop one). It talks to the same backend (`../backend-spring-boot`) and prints receipts to **Bluetooth** (Android) and **Wi-Fi** thermal printers, and saves reports as **A4 PDF**. English and Khmer. Android and iOS.

## First run

1. Install the app and open it. On the login screen tap **Server address** and enter the backend, for example `http://192.168.1.13:8081`, then **Test connection** and **Save**. The phone must be on the same network as the server. (A build can also pre-set it: `--dart-define=API_BASE_URL=http://...`.)
2. Sign in with a backend account.
3. Open **More → Settings → Printers** (or **More → Printers**) and pick how to print:
   - **Bluetooth** (Android only): pair the printer in the phone's Bluetooth settings first, then choose it in the list.
   - **Wi-Fi**: enter the printer's IP address and port (9100 for almost all receipt printers), then **Test connection**.
   - **System print**: the phone's own print dialog (pages, not thermal rolls).
   Choose **58 mm** or **80 mm** paper, **Save printer**, then **Print test**.
4. Open a shift (**More → Shifts**) before selling if your store requires it.

## What is in it

Register (search, categories, barcode scan, cart, modifiers, notes, discount, customer, loyalty reward), held tickets and table sessions (hold, resume, move table, send to kitchen), payment (cash with USD/KHR, card and other methods, change), receipts (list, detail, reprint, refund, restore), shifts, items, categories, modifiers, units, customers, rewards, discounts, inventory (13 screens), reports (14, each with Save PDF and Print A4), employees, users, roles, permissions, tables, reservations, order audit log, settings. Everything is under **More** except Register, Tickets and Receipts.

## Printing notes

- Khmer text and kitchen/bill slips are sent as one image (`GS v 0`), so they need the app open. English-only receipts are sent as text.
- Bluetooth sends the whole job in one write; Wi-Fi sends it in paced chunks. Do not "optimise" these, they fix garbled prints.
- **Settings → Printers → Advanced → "Pull paper back before printing"** (`ESC j`) is off by default. Some printers print garbage with it; turn it on only if yours supports it.
- A4 reports never use the thermal printer.

## Known limits

- Not ported from the desktop app: split payments, pay-later (credit) sales, the credit payment receipt, multi-table combined bills, waiting-number tickets, Print All receipts, email receipt, customer-display and scanner pairing, offline mode.
- iPhone: Bluetooth thermal printers are not supported (classic Bluetooth). Use Wi-Fi or System print.
- Screens were laid out and tested down to a 320 dp wide phone and up to a tablet.
- The product list falls back to built-in **demo products** if the products request fails (inherited from the desktop app). Check the server address if you see products you did not create.
- The Khmer strings whose key starts with `mobile` were written by the developer assistant and need a native speaker's review.

## Build and test

```
flutter pub get
flutter gen-l10n
flutter analyze
flutter test                          # 105 tests, no backend or device needed
flutter build apk --release           # Android
flutter test integration_test/app_flow_test.dart -d <device id>   # runs the real app on a device with a canned backend
```

- Android release is signed with the **debug key** (`android/app/build.gradle.kts`). Make a keystore and a release `signingConfig` before publishing.
- The Android application id is `com.kaknnea.meanleap.mobile`.
- iOS: there is no `ios/Podfile` yet (Flutter creates it on a Mac at the first `flutter build ios`). On a Mac: run `flutter build ios`, then add the `permission_handler` macros to the `post_install` block of the new Podfile (`PERMISSION_BLUETOOTH=1`, `PERMISSION_CAMERA=1`, `PERMISSION_PHOTOS=1`) or permission requests will always come back denied, and check the deployment target against `mobile_scanner`. The iOS build has never been run.

## What has been tested on real hardware

Tested: debug and release build install and start on an OPPO CPH2711 (Android 16); the Khmer login screen; the whole flow sign in → add to cart → payment page → More → Printers (canned backend, `integration_test/app_flow_test.dart`); a Khmer + English A4 PDF generated on the phone and checked by eye.

**Not tested:** any print on a real printer (Bluetooth or Wi-Fi, 58 or 80 mm, English or Khmer slips, receipts); anything against the real backend (login, sales, reports, inventory, settings saves); sharing or printing a PDF through the phone's system sheet; iOS in any way.
