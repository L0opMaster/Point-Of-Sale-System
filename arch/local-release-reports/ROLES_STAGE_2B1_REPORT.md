# Roles & permissions: Stage 2B.1 report (decisions on 2B)

Prepared 2026-10-19. Paths relative to `MenaLeabTest/`. Nothing committed; no git command was used. **Waiting for your review.**

## 1. Verdict

All five decisions are implemented on the server and in both apps, with tests, and the Khmer drafts are left for your review (decision 6). Backend, POS and mobile suites are green apart from the 6 known POS failures. Three things behave differently from how the brief may read, and need your eye (section 8): **Void of a completed sale is a full refund** (the sale ends REFUNDED, because completed sales can never be set to VOID without breaking Daily/X/Z); the **hold-time discount check only asks when a save raises the discount**; and the **refund rule for holders changed for everyone with `POS_REFUND`** (small refunds no longer ask for a manager's password, big ones need a different person).

## 2. What changed, per decision

### 1. "My account & device" (always visible)
- **POS:** new drawer entry visible to every signed-in user (not behind any permission) opening `SettingsModulesScreen(deviceOnly: true)`: the person's account (name, e-mail, role, change password), language, dark mode, main colour, and **this device's printer** (the device-local thermal printer section). It loads no store setting (tested: any call to the store settings fails the test). The Settings menu and screen are unchanged and stay behind `SETTINGS_MANAGE` (company, tax, payment methods, POS settings, limits, modules).
- **Mobile:** an always-visible "My account & device" group in More: this device's printer (moved out of the Settings group), change my password, dark mode. Language and server address were already always visible.

### 2. Void (highest priority)
- **Deleting a held ticket**: if it was **sent to the kitchen** (a kitchen ticket that is not cancelled) **or has any payment**, it needs `VOID_SALE` or a manager's one-time token **and a reason**. An empty or never-sent ticket stays free to delete. The ticket is **never hard-deleted**: it stays as a voided record with `voided_at`, `voided_by_id`, `void_reason` (existing columns that nothing filled before) and the new `void_approver_id` (V175). Taking every line off such a ticket is treated as the same void (it used to void it silently). AUDIT mode lets it through and logs `VOID_WITHOUT_APPROVAL` / `VOID_NO_REASON`; ENFORCE answers 403 `APPROVAL_REQUIRED` (naming the action, the ticket and its total) or 400 for a missing reason. New `POST /api/pos/open-tickets/{id}/void` (reason, token) and `DELETE` accepts the same body; the ticket response says `voidNeedsApproval`, so the apps ask first, even in AUDIT mode.
- **Void on a completed sale** (receipt detail, both apps; reason required, shared approval dialog for a user without `VOID_SALE`): the server voids a PAID sale by **one full refund of everything paid** (one refund per payment method, stock and loyalty back, cash drawer event), with the void approval standing in for the refund approval; the sale ends **REFUNDED**, with the reason, voider and approver recorded. Credit sales, and sales already refunded in part, are still corrected by a return or refund (clear message). Existing void/delete of unpaid sales is unchanged apart from recording the same four fields and requiring a reason in ENFORCE.
- **Approvals report**: new section **A08** lists voided sales and deleted held tickets (who, why, approver, kitchen tickets, paid amount).

### 3. Hold with a discount
`HeldTicketService` now applies the same rule as a sale when a ticket is **held**: a save that **raises** the ticket's discount (invoice + line) needs `DISCOUNT_APPLY` within the store limit, `DISCOUNT_OVER_LIMIT`, or a manager's token bound to the total discount (`approvalTokens` on the hold). A save that keeps or lowers the discount asks nobody, so a ticket approved once is not asked again on every resume and re-hold. AUDIT logs, ENFORCE refuses. Both apps ask up front (even in AUDIT) and repeat on a 403.

### 4. Mobile bottom tabs
Register, Tickets and Receipts show only with `POS_SALE` (same map as the drawer); More is always there. With one destination left the bar is dropped. The index follows the tab, so a permission change cannot leave the user on a missing tab.

### 5. Refunds
- **V174** `business_settings.refund_approval_limit`, seeded by currency (KHR 400000, USD 100, other 100); in `GET/PUT /api/settings/pos` (`SETTINGS_MANAGE`, validated >= 0) and in `/api/auth/me` (`refundApprovalLimit`, `refundApprovalExempt`). Editable in POS Settings in both apps next to the other limits.
- A holder of `POS_REFUND` refunds **alone up to the limit**; above it **another user who may refund** must approve (a token, or that user's credentials; **never the same person** - the server refuses it). The **OWNER never needs approval**. A caller without `POS_REFUND` always needs a token (unchanged). Above the limit with nothing supplied the server answers 403 `APPROVAL_REQUIRED` (action, sale, amount), so the app opens the approval dialog. The refund dialogs (both apps) no longer ask for credentials; the approval is a separate step in the shared dialog.
- This replaces the old amount/method rules (50.00, non-cash, manual amount) for callers wired to the policy.

### 6. Khmer
Left as drafts: 18 new strings in `KHMER_STRINGS_REVIEW.md`, section D.

## 3. Tests

| Suite | Run | Pass | Fail | Skip | Notes |
|---|---|---|---|---|---|
| Targeted backend (8 classes: the new `VoidHoldRefundPolicyIntegrationTest` with 30 cases, the V172/V174 currency migrations, approvals, the changed old tests) | 127 | 127 | 0 | 0 | |
| Backend full (a fresh disposable MySQL 8.0 container) | 1752 | 1752 | 0 | 0 | was 1722 (+30 new) |
| POS Flutter full (`render_receipt_png_test` excluded) | 1692 | 1686 | 6 | 0 | the 6 are the known ones by file: `daily_report_test`, `dining_session_ticket_card_test`, `kitchen_send_toggle_test`, `kitchen_ticket_status_live_test`, `pos_screen_test`, `settings_modules_screen_test`; was 1663 |
| Mobile Flutter full | 473 | 473 | 0 | 0 | was 454 |

New tests. **Backend** (`VoidHoldRefundPolicyIntegrationTest`, both modes): an empty or never-sent ticket deleted freely and kept as a record; a kitchen-sent ticket refused in ENFORCE with the action/target/amount in the body; with a token and reason voided with the approver recorded; reason required even with a token; a ticket with a payment guarded; a `VOID_SALE` holder needs no token but a reason; AUDIT lets it through and logs both violations; the ticket reports `voidNeedsApproval`; emptying a sent ticket is not a silent void; a completed sale: cashier refused, voided by full refund with approval (REFUNDED, payment reversed, drawer event, audit row, approver recorded), reason required, holder direct, AUDIT logs, a refunded sale not voided again; the A08 report row; hold: over limit refused, token accepted, re-hold unchanged asks nothing, raise asks, lower free, within limit free, line discounts count, no `DISCOUNT_APPLY` asks for any discount, AUDIT logs; refunds: alone within the limit, 403 naming action and amount above it, other user's token or credentials accepted, the same person refused (credentials and token), OWNER exempt, no `POS_REFUND` still needs a token, the limit is a store setting (raise it and a big refund goes through), settings validation and `/me`. Plus V174 seeding by currency (KHR, `khr `, USD, EUR, THB) in the legacy-data migration test. **POS and mobile**: `my_account_device_test` (POS), `void_and_hold_flows_test` (delete flows with and without the server's flag, reason required, approval cancelled/asked/not asked for a `VOID_SALE` holder, reactive 403; hold discounts over/within/manager/cancelled/reactive; Void on the receipt), `refund_limit_flow_test` (no credentials; within the limit alone; above it a second person; owner; no `POS_REFUND`; cancelled), the refund-limit field in `approval_limits_settings_test`, and for mobile `stage_2b1_mobile_test` (void, refund limit, held tickets, bottom tabs for CASHIER/MANAGER/OWNER/ACCOUNTANT/SYSTEM_ADMIN and an edited role, More: My account & device for all five roles).

Existing tests whose premise changed on purpose and were updated: `SaleServiceCreditTest` (a paid sale is no longer "rejected" by void; a partially refunded one still is), `CustomerCreditFinancialIntegrationTest` and `SaleLifecycleProtectionIntegrationTest` (void of a paid sale is a full refund), `ShiftCashEventIntegrationTest` (a non-cash refund by a `POS_REFUND` holder above the limit gets the 403 naming the approval instead of "Manager email is required"), `RolesPreflightReadonlySqlIntegrationTest` (the approvals report now has 8 statements), mobile `login_flow_test` (the four tabs need a user who can sell).

## 4. Split status

Every file edited in this stage was copied first: files touched for the first time go to `roles-holding/_pre_2b_backups/` (their true pre-roles state, which the swap in `ROLES_COMMIT_PLAN.md` Section 1 uses); files already modified in 2B have their state **before 2B.1** in `roles-holding/_pre_2b1_backups/` (the pre-2B copies are not overwritten). `roles-2b-files.txt`, `MANIFEST.txt` (sha256 of every roles file), the three lists and `ROLES_COMMIT_PLAN.md` (counts, V164-V175, commit table) are updated; `cart_panel.dart` (backed up, not changed after all) was dropped from the list. Every modified file has a pre-roles source (checked).

## 4b. Files

73 files changed or created in Stage 2B.1 (the same list, with whether each also carries inventory changes, is in `release-prep/roles-commit-plan/roles-2b-files.txt`). **N** = created in this stage, **M** = modified in this stage.

**Backend (main)** (14)

- M `backend-spring-boot/src/main/java/com/kaknnea/pos/controller/HeldTicketController.java`
- M `backend-spring-boot/src/main/java/com/kaknnea/pos/controller/MeController.java`
- M `backend-spring-boot/src/main/java/com/kaknnea/pos/domain/BusinessSettings.java`
- N `backend-spring-boot/src/main/java/com/kaknnea/pos/domain/Sale.java`
- M `backend-spring-boot/src/main/java/com/kaknnea/pos/dto/AuthDtos.java`
- N `backend-spring-boot/src/main/java/com/kaknnea/pos/dto/HeldTicketDtos.java`
- M `backend-spring-boot/src/main/java/com/kaknnea/pos/dto/SettingsDtos.java`
- N `backend-spring-boot/src/main/java/com/kaknnea/pos/service/HeldTicketService.java`
- M `backend-spring-boot/src/main/java/com/kaknnea/pos/service/PolicyGate.java`
- M `backend-spring-boot/src/main/java/com/kaknnea/pos/service/SaleService.java`
- M `backend-spring-boot/src/main/java/com/kaknnea/pos/service/SecurityPolicyService.java`
- M `backend-spring-boot/src/main/java/com/kaknnea/pos/service/SettingsService.java`
- N `backend-spring-boot/src/main/resources/db/migration/V174__refund_approval_limit.sql`
- N `backend-spring-boot/src/main/resources/db/migration/V175__sale_void_approver.sql`

**Backend (tests)** (7)

- M `backend-spring-boot/src/test/java/com/kaknnea/pos/controller/CustomerCreditFinancialIntegrationTest.java`
- M `backend-spring-boot/src/test/java/com/kaknnea/pos/controller/RolesMigrationsLegacyDataIntegrationTest.java`
- M `backend-spring-boot/src/test/java/com/kaknnea/pos/controller/RolesPreflightReadonlySqlIntegrationTest.java`
- M `backend-spring-boot/src/test/java/com/kaknnea/pos/controller/SaleLifecycleProtectionIntegrationTest.java`
- M `backend-spring-boot/src/test/java/com/kaknnea/pos/controller/ShiftCashEventIntegrationTest.java`
- N `backend-spring-boot/src/test/java/com/kaknnea/pos/controller/VoidHoldRefundPolicyIntegrationTest.java`
- N `backend-spring-boot/src/test/java/com/kaknnea/pos/service/SaleServiceCreditTest.java`

**POS app (lib)** (19)

- M `frontend-flutter-pos/lib/core/providers/me_provider.dart`
- M `frontend-flutter-pos/lib/core/services/approval_coordinator.dart`
- N `frontend-flutter-pos/lib/features/pos/models/cart_models.dart`
- N `frontend-flutter-pos/lib/features/pos/providers/held_ticket_provider.dart`
- M `frontend-flutter-pos/lib/features/pos/screens/_pos_drawer.dart`
- M `frontend-flutter-pos/lib/features/pos/screens/drawer_permissions.dart`
- M `frontend-flutter-pos/lib/features/pos/screens/open_ticket_page.dart`
- M `frontend-flutter-pos/lib/features/pos/screens/pos_settings_screen.dart`
- M `frontend-flutter-pos/lib/features/pos/screens/receipts_screen.dart`
- N `frontend-flutter-pos/lib/features/pos/screens/settings_modules_screen.dart`
- N `frontend-flutter-pos/lib/features/pos/services/held_ticket_service.dart`
- N `frontend-flutter-pos/lib/features/pos/widgets/held_tickets_dialog.dart`
- N `frontend-flutter-pos/lib/features/pos/widgets/void_reason_dialog.dart`
- M `frontend-flutter-pos/lib/l10n/app_en.arb`
- M `frontend-flutter-pos/lib/l10n/app_km.arb`
- M `frontend-flutter-pos/lib/l10n/generated/app_localizations.dart`
- M `frontend-flutter-pos/lib/l10n/generated/app_localizations_en.dart`
- M `frontend-flutter-pos/lib/l10n/generated/app_localizations_km.dart`
- M `frontend-flutter-pos/lib/main.dart`

**POS app (tests)** (4)

- M `frontend-flutter-pos/test/approval_limits_settings_test.dart`
- N `frontend-flutter-pos/test/my_account_device_test.dart`
- N `frontend-flutter-pos/test/refund_limit_flow_test.dart`
- N `frontend-flutter-pos/test/void_and_hold_flows_test.dart`

**Mobile app (lib)** (17)

- M `frontend_flutter_mobile_app/lib/core/providers/me_provider.dart`
- M `frontend_flutter_mobile_app/lib/core/services/approval_coordinator.dart`
- N `frontend_flutter_mobile_app/lib/features/pos/models/cart_models.dart`
- N `frontend_flutter_mobile_app/lib/features/pos/providers/held_ticket_provider.dart`
- M `frontend_flutter_mobile_app/lib/features/pos/screens/drawer_permissions.dart`
- N `frontend_flutter_mobile_app/lib/features/pos/screens/held_tickets_page.dart`
- M `frontend_flutter_mobile_app/lib/features/pos/screens/pos_settings_screen.dart`
- M `frontend_flutter_mobile_app/lib/features/pos/screens/receipt_detail_page.dart`
- N `frontend_flutter_mobile_app/lib/features/pos/services/held_ticket_service.dart`
- N `frontend_flutter_mobile_app/lib/features/pos/widgets/void_reason_dialog.dart`
- N `frontend_flutter_mobile_app/lib/features/shell/app_shell.dart`
- M `frontend_flutter_mobile_app/lib/features/shell/more_page.dart`
- M `frontend_flutter_mobile_app/lib/l10n/app_en.arb`
- M `frontend_flutter_mobile_app/lib/l10n/app_km.arb`
- M `frontend_flutter_mobile_app/lib/l10n/generated/app_localizations.dart`
- M `frontend_flutter_mobile_app/lib/l10n/generated/app_localizations_en.dart`
- M `frontend_flutter_mobile_app/lib/l10n/generated/app_localizations_km.dart`

**Mobile app (tests)** (3)

- M `frontend_flutter_mobile_app/test/approval_limits_settings_test.dart`
- N `frontend_flutter_mobile_app/test/login_flow_test.dart`
- N `frontend_flutter_mobile_app/test/stage_2b1_mobile_test.dart`

**Release documents and reports** (9)

- N `local-release-reports/ROLES_STAGE_2B1_REPORT.md`
- M `release-prep/KHMER_STRINGS_REVIEW.md`
- M `release-prep/ROLES_COMMIT_PLAN.md`
- M `release-prep/ROLES_PERMISSIONS_DESIGN.md`
- M `release-prep/ROLES_RELEASE_PLAN.md`
- M `release-prep/ROLES_ROLLBACK_PLAN.md`
- M `release-prep/roles-commit-plan/roles-2b-files.txt`
- M `release-prep/roles_approvals_report_readonly.sql`
- M `release-prep/roles_preflight_readonly.sql`

## 5. Disclosures

- **Backup rule broken once more, and reconstructed:** the mobile `app_en.arb`, `app_km.arb` and the three generated `app_localizations*.dart` got their 18 new strings (and `flutter gen-l10n`) before their before-2B.1 copy was made; the copy in `_pre_2b1_backups/` was rebuilt by removing those 18 keys and regenerating. It does not change the swap (those files are restored from the pre-2B copies), but it is not a byte-exact copy of the real before-state.
- **Where the copies are:** the brief asked for `_pre_2b_backups/`; that folder must keep each file's state before ANY roles work, so for files already modified in 2B the state before this stage went to `_pre_2b1_backups/` instead of overwriting it.
- **The refund rule changed for every holder of `POS_REFUND`**, not only the cashier: below the limit there is no second person any more, including for non-cash refunds that used to need a manager (the old 50.00 / non-cash / manual-amount rules no longer apply for callers wired to the policy). The old unit tests of those rules were updated, not deleted.
- **Void of a completed sale was tested with a single cash payment only.** The server refunds per payment method (the last one takes the remainder), but a sale paid with two methods has no test yet. The refund is recorded on the voider's open shift (as every refund is), so a void needs an open shift; a closed original shift is not reopened.
- **Old apps** send `DELETE` with no body: in ENFORCE they get 403 for a ticket that was sent to the kitchen or paid on.
- **Cancel-from-the-cart** (cart panel "cancel ticket" for a resumed ticket) records the fixed reason "Cancelled from the till" and asks the manager through the dialog when the ticket needs it; it does not ask the cashier for a reason.
- **Observation, not changed:** by reading the code, the held-ticket request carries each cart line's discount under `discountAmount` while the endpoint reads `discount`, so line discounts may not be stored by a hold (only the invoice discount is). The hold-time check therefore counts what the server stores. Not verified at run time.
- **Not done:** no click-through on a device, no printing, no Khmer layout check, and no widget test for the delete flows of the cart panel and the dialog in the POS Held Tickets popup (the same provider path is covered by the Open Tickets page and the provider tests).
- No git command was run (the `.git/index` is read by my backup script to tell committed files from changed ones, as before). The disposable MySQL container of this stage was removed and its credentials file shredded; no secret was printed; your `mysql` and `phpmyadmin` containers and the stash were not touched. Gradle cache files under each app's `android/.gradle/` changed while tools ran and are not part of any list.

## 6. Decisions for the owner

1. **A completed sale voided = a full refund (status REFUNDED).** I did not allow status VOID on a completed sale: the server refuses that on purpose (Daily, X and Z already counted it; Phase 64B). If you want the receipt to read "VOID" too, that needs a reporting change; say so.
2. **Refunds by a `POS_REFUND` holder up to the limit need nobody.** Is the default limit right (KHR 400000, USD 100)? A lower limit means more second-person approvals; editable in POS Settings.
3. **Hold-time discount asks only when a save raises the discount.** Alternative: ask on every hold of a discounted ticket (more prompts, no gap).
4. **Line discounts on held tickets** (see disclosures): fix the field name so holds keep them?
5. **Old apps in ENFORCE**: acceptable that an old app cannot delete a ticket that was sent to the kitchen (it gets the 403)?
6. **Khmer** drafts (section D of the review file) need your reading.

## 7. My next steps

Nothing to run. When you are ready: review sections 5 and 6, then follow `release-prep/ROLES_COMMIT_PLAN.md` (Section 1 swaps to the inventory-only state, Section 2 brings back all roles files and commits them on `security/roles-permissions`).

