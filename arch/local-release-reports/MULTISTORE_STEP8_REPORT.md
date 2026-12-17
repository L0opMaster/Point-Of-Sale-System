# Multi-store Step 8 — settings leftovers, receipts everywhere, printers check

Decisions 27 and 28 were added to `MULTISTORE_DECISIONS.md` first. No git command, no production, no existing database; the tests ran on a disposable MySQL container (now removed). **No migration was needed** (V179 is still free; a new store's settings row is created in code).

## 1. Verdict
Done and verified. The company limits can no longer be changed from POS Settings or by a user without access to every store; "Company & store settings" has its own menu entry; every receipt type (printed on POS and mobile, PDF, email) shows the sale's store header including the tax-id line; a new store gets its settings row. Printers are per device and nothing in them is global in a way that breaks a second store.

## 2. Security fix (decision 27)
* **Old limit boxes removed** from POS Settings in both apps (discount, cash-out, refund; their load / validate / save code too). A card with a link **"Company & store settings"** replaced them. POS Settings no longer sends any limit when it saves (tested for an administrator and a cashier).
* **`PUT /api/settings/pos`**: a request that *changes* the discount, cash-out or refund limit needs access to every store (`StoreScopeGuard.requireAllStores`): AUDIT logs `STORE_SCOPE_VIOLATION` and allows, ENFORCE 403. Sending the value a limit already has is not a change, so a form that sends every field back keeps working with `SETTINGS_MANAGE` alone; other POS fields keep `SETTINGS_MANAGE`.
* **Also guarded:** `require-shift` where it is edited (`PUT /api/settings`, `/business`, `/general`), because it is a company limit too (decision 27). Alert hours and the held-ticket timeout have no old writer; they are only set through the Step 7 endpoints, which already need all-stores access for the company values.
* Tests: ENFORCE 403 for a one-store manager and for a two-of-three-stores user, AUDIT logs and allows, an owner / all-stores user succeeds, other fields and unchanged limits unaffected, `/general` require-shift.

## 3. Menu entry
* **POS drawer:** a separate tile **"Company & store settings"** directly under "Settings" (permission `SETTINGS_MANAGE`, route `/store-settings`).
* **Mobile More:** an entry inside the Settings group (same permission).
* **I kept the icon** on POS Settings as well (harmless, one more way in); say if you want it removed.

## 4. Receipts everywhere (decision 28)
| Receipt | Where it is built | What it shows |
|---|---|---|
| Printed 58 / 80 mm (ESC/POS text and Khmer bitmap) | `EscPosReceiptBuilder` from `ReceiptViewModel` | the sale's store name, address, phone, **tax-id line under the phone** (only when set), footer |
| Printed A4 / PDF page and on-screen preview | `print_service` PDF + `ReceiptPreviewScreen` / mobile `ReceiptPaperView` from the same `ReceiptViewModel` | the same |
| Server PDF (A4 invoice and 80 mm slip) | `SaleService.invoiceHtml` (new, the HTML behind `invoicePdf`) | the same, tax-id under the phone |
| Email | `EmailService.buildReceiptEmailHtml` (new): subject and header use the store's name; the footer cell adds address, phone, tax-id line and footer text | the same |
| Receipt endpoint | `SaleService.receipt` | store header (Step 7) + new `taxIdLine` |
* Sources of the header: a sale's receipt carries its store's header from the server; bills and tickets built on the device use `companyProfileProvider`, which now lays the header of the store the app works in over the company profile (skipped when no store is known, and the company-profile EDIT form does not use it, so a store value can never be saved as the company's). `ReceiptViewModel.taxIdLine` is null (never an empty line) when the store has none.
* **No store known (item 6):** a till / waiter asking for the receipt header with no known store (several stores, no register, none picked) gets the company header as before, and a `RECEIPT_HEADER_WITHOUT_STORE` NOTICE is written; so is a sale receipt whose sale has no store in a multi-store shop. An admin screen without the POS right is not logged; a device with a store is not logged.
* Tests: sale A → store A's name / address / phone / tax-id / footer in the A4 and 80 mm HTML, the email and the receipt; sale B → the company header and no tax-id line; ESC/POS 58 and 80 mm print the tax-id only when set; the profile overlay.

## 5. New stores get a settings row
`StoreService.create` now inserts the `store_settings` row (all NULL = inherit) in the same transaction. Test: the row exists with every value NULL, the settings API shows it all inherited, and a later save does not duplicate it. Stores created some other way (a script, a test) still work: a store without a row inherits everything and its first save creates the row.

## 6. Printers: where configuration lives
| What | Where it lives today | Level |
|---|---|---|
| Printer connection (Bluetooth address, USB ids, network host:port, Windows printer name), paper size 58 / 80, margins, font scale | `SharedPreferences` key `thermal_printer_config` on the device (POS: Settings modules; mobile: `printer_settings_page`) | **per device** (per app install) |
| Which register / store a device prints for | the device's register binding (`devices.register_id` → `registers.store_id`) — no printer fields on devices or registers | per device → register → store |
| Auto-print after payment, show customer / barcode on the receipt | `business_settings` (company) | company-wide switches |
| `receiptPaperWidth`, `kitchenPrinterName`, `invoice_settings.printer_name / printer_type / printer_address` | stored on the company rows and editable in Settings, but **no code reads them to print** (checked: nothing in the backend or either app routes a job by them) | company, unused |
| Server-side printing | none — the backend only renders HTML / PDF and never talks to a printer | — |
| Kitchen display app | shows tickets on screen; it does not print | — |

**Verdict: printers are already per device**, and each POS device prints on its own printer, so a second store works with no change. **No printer change was made.** Things that are global but do not break a second store: the auto-print switch (all stores auto-print or none — each on its own printer) and the three unused company strings above (misleading, but nothing uses them).
**Would break a store later (not done, proposal only):** if kitchen slips or receipts were ever printed *by the server* or sent to a *shared* network printer list, the unused company `kitchenPrinterName` / `printer_*` fields would route every store to one printer. Fix: a printer list per register (`register_printers`: kind, transport, address) chosen by the device's register — size **M** (migration, API, settings screen, routing); and, if a store should differ, auto-print / customer / barcode flags as per-store settings — size **S** (three more `store_settings` columns and the resolver).

## 7. Tests
Backend: the Step 8 tests were written before the code, but I ran them only after writing it (no red run for the backend part). Flutter: red first for the limit boxes (3 failing), the menu entries (2 failing), the printed tax-id and the profile overlay.

| Suite | Run | Pass | Fail | Skip | Notes |
|---|---|---|---|---|---|
| Backend baseline (end of Step 7) | 1926 | 1926 | 0 | 0 | |
| New `MultiStoreStep8IntegrationTest` | 9 | 9 | 0 | 0 | limits on PUT /pos (ENFORCE / AUDIT / owner / unchanged / require-shift), A4 + 80 mm HTML, email, receipt endpoint, no-store notice, new-store row |
| Backend full, after Step 8 | **1935** | **1935** | 0 | 0 | = 1926 + 9 |
| POS Flutter (all except `test/tools/`) | 1719 | 1713 | 6 | 0 | only the 6 known: `daily_report_test`, `dining_session_ticket_card_test`, `kitchen_send_toggle_test`, `kitchen_ticket_status_live_test`, `pos_screen_test` (compile error), `settings_modules_screen_test`; `render_receipt_png_test` not run (hangs headless); +9 new / rewritten |
| Mobile Flutter | 499 | 499 | 0 | 0 | +8 |

Isolation: container `kaknnea-multistore-mysql` (`mysql:8.0`, no bind mounts, `/var/lib/mysql` on tmpfs, only `127.0.0.1:<random>` - not 3306/3310, random credentials in a mode-600 file never printed); the only `kaknnea*` database was `kaknnea_pos_test`; the existing `mysql`, `phpmyadmin`, `kaknnea-paging-test-mysql` containers were not touched; container removed, credentials shredded.

## 8. Files (backups in `/home/luffy/KAKNNEA/multistore-backups/step8/`, list in `FILES.txt`; ★ = roles also changed it)
New — backend: test `MultiStoreStep8IntegrationTest`. POS and mobile: tests `receipt_store_header_test`, `company_profile_store_header_test`. Report: this file.
Modified — backend: `SettingsService`★, `SaleService`★, `EmailService`, `PolicyGate`★ (new notice rule), `StoreService`. POS: `pos_settings_screen`★, `_pos_drawer`★, `drawer_permissions`★, `main.dart`★, `receipt_models`★, `receipt_view_model`, `escpos_receipt_builder`, `print_service`, `receipt_preview_screen`, `company_provider`, `settings_service`, `payment_screen`★, `dining_session_ticket_card`, `held_tickets_dialog`★, `open_ticket_page`★, `receipts_screen`★, ARB and generated l10n★. Mobile: `pos_settings_screen`★, `more_page`★, `receipt_models`★, `receipt_view_model`, `escpos_receipt_builder`, `print_service`, `receipt_paper_view`, `print_actions`, `company_provider`, `settings_service`, ARB and generated l10n★. Tests changed: `approval_limits_settings_test` (both apps, rewritten for the removed boxes), `drawer_permissions_test`, `more_page_test`. Docs: `MULTISTORE_DECISIONS.md` (27, 28), `MULTISTORE_ENFORCE_CHECKLIST.md` (4e). Other apps: **not edited**.

## 9. Disclosures
* **Backup order:** I appended the `settingsLimitsMoved` string to the four ARB files before backing them up; I removed that one entry, backed the files up, and put it back, so the backups are the true pre-edit files. Every other file was backed up before its first edit. I also added then removed one wrongly recorded line in `FILES.txt`. `StoreSettingsService.java` was backed up but not changed.
* **Backend tests were not run red first** (see §7).
* **Mobile printing** also got the tax-id line (same edits as POS); mobile's reports, inventory PDFs and other headers read the company profile, which now carries the store header too, so their header shows the store's name and address (they print no tax-id line).
* The profile overlay changes the **business name shown in the POS AppBar / drawer** to the store's display name where a store sets one.
* The email shows the store header inside the existing footer cell (no redesign); the server PDF puts the tax-id line under the phone.
* Not tested end to end: a real printer, a real SMTP send, and the screens against the running backend.
* The old `PUT /api/settings/pos` accepts limit fields from other clients (Angular) and now applies the all-stores rule to them.

## 10. Decisions for you
1. Keep the icon on POS Settings next to the new drawer / More entry, or remove it?
2. Make auto-print / show-customer / show-barcode per-store settings (size S), or leave them company-wide?
3. Plan the per-register printer list (size M) now, or only when server-side / shared-network printing is wanted?
4. Remove or ignore the unused company printer fields (`kitchenPrinterName`, `receiptPaperWidth`, `invoice_settings.printer_*`) so nobody mistakes them for working settings?

## 11. My next steps (not started — stopped as instructed)
Step 9: per-store invoice prefix and counter (decision 6), then the finance store tag (decision 16); before ENFORCE, work through checklist items 3, 4, 4b, 4d and 4e.
