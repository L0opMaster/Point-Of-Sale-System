# Roles & permissions: Stage 2B.2 report (decisions on 2B.1)

Prepared 2026-10-19. Paths relative to `MenaLeabTest/`. Nothing committed; no git command was used. **Waiting for your review.**

## 1. Verdict

All seven decisions are done on the server and in both apps, with tests. Backend 1767/1767, mobile 477/477, POS 1690 pass with only the 6 known failures (plus the `render_receipt_png_test` developer tool, which hangs headless as before). The line-discount test found a **real bug** before any fix: discounts were lost when a ticket was held.

## 2. What changed per item

1. **Void = one full refund per payment method, ends REFUNDED** (kept). The receipt response now carries `voided`, `voidedAt`, `voidReason`, `voidedBy`, `voidApprover`; both apps show a red VOIDED line, the date and reason, and "By X, approved by Y" under the paper receipt. The printed copy is unchanged (disclosure 2).
2. **Refund limit defaults**: V174 itself now adds the column with default 50 and seeds 200000 KHR / 50 USD / 50 for any other currency. Entity default and `SecurityPolicyService` fallback are 50. `RolesMigrationsLegacyDataIntegrationTest` updated (200000 / 50 / 50 / 50 / 50).
3. **Non-cash refunds always need a second POS_REFUND user**, any amount, never the same person; OWNER exempt; cash keeps the one-person-under-the-limit rule (`SaleService.refundNeedsApproval`).
4. **Hold asks only when the discount rises**: unchanged.
5. **Line discounts on hold**: fixed (see section 3).
6. **Void of a two-method sale** test added.
7. **ROLES_RELEASE_PLAN.md** section 9: "Update all devices before switching to ENFORCE."

## 3. Line-discount test result BEFORE the fix

`Stage2b2PolicyIntegrationTest` (4 line-discount tests) before any change: **2 failures and 1 error, 1 pass**.
- A line sent as the apps send it (`discountAmount`, per unit) was stored with discount 0; holding the ticket again and reading it back showed no discount; the response had no `discountAmount` field. A line sent with `discount` (line total) already worked.
- So the suspected mismatch was real: the apps' hold payload lost every line discount.

Fix: the server accepts both names (`discount` = line total wins, else `discountAmount` x qty) and returns both (`discount` and per-unit `discountAmount`). Both apps now send `discount` (line total, rounded to cents) via `CartItem.toHeldTicketJson()` in all four hold sites, and keep `discountAmount`. After the fix: 4/4 pass.

## 4. Test results

| Suite | Run | Pass | Fail | Notes |
|---|---|---|---|---|
| Backend targeted (Stage2b2Policy 14, VoidHoldRefundPolicy 30, RolesMigrationsLegacyData 4, ShiftCashEvent 11, CustomerCreditFinancial 35) | 94 | 94 | 0 | |
| Backend full | 1767 | 1767 | 0 | 0 skipped; was 1752 |
| Mobile Flutter full | 477 | 477 | 0 | was 473 |
| POS Flutter full | 1697 | 1690 | 7 | the 6 known (`daily_report_test`, `dining_session_ticket_card_test`, `kitchen_send_toggle_test`, `kitchen_ticket_status_live_test`, `pos_screen_test`, `settings_modules_screen_test`) + `test/tools/render_receipt_png_test.dart` (developer tool, hangs headless, OPEN_ITEMS C2; excluded in the 2B.1 count) |
| New app tests (both apps) | 4 each | 4 each | 0 | hold payload carries `discount`, receipt void fields, ordinary refund not voided |

New backend tests: cash under limit alone; cash over limit needs another user (and a token then works); non-cash $1 needs approval; non-cash with another user's token or credentials goes through; same person refused; owner exempt for non-cash; caller without POS_REFUND needs a token for cash; column default 50; receipt of a voided sale shows reason/approver; plain refund not marked voided; 4 line-discount tests; two-method void (one refund per method, amounts, stock back, drawer event only for the cash part).

## 5. Split status

Backups of every touched file are in `roles-holding/_pre_2b2_backups/` (32 files; the new test files have none). `roles-2b-files.txt`, `roles-holding/MANIFEST.txt` and `ROLES_COMMIT_PLAN.md` were synced by `finalize.py` at the end: 309 files, sha256 of all 309 verified against the MANIFEST (0 mismatches). Inventory-only state is still restorable from the earlier backups.

## 6. Files changed

Backend: `BusinessSettings`, `HeldTicketDtos`, `ReceiptDtos`, `HeldTicketService`, `SaleService`, `SecurityPolicyService`, `V174__refund_approval_limit.sql`; tests `CustomerCreditFinancialIntegrationTest`, `RolesMigrationsLegacyDataIntegrationTest`, new `Stage2b2PolicyIntegrationTest`.
Both apps: `cart_models.dart`, `held_ticket_provider.dart`, `receipt_models.dart`, `app_en.arb`, `app_km.arb`, the three generated l10n files, POS `receipts_screen.dart`, mobile `receipt_detail_page.dart`, new `test/stage_2b2_held_ticket_and_receipt_void_test.dart`.
Docs: `ROLES_RELEASE_PLAN`, `ROLES_ROLLBACK_PLAN`, `ROLES_PERMISSIONS_DESIGN`, `ROLES_COMMIT_PLAN`, `KHMER_STRINGS_REVIEW`, this report.

## 7. Disclosures

1. **The apps' manual refund always sends method CASH** (both apps). The non-cash rule therefore applies to API callers and to nothing in the apps' refund button today; non-cash sales are reversed through Void, which carries its own approval. If you want a per-method refund in the app, that is a new feature.
2. VOIDED appears on the on-screen receipt only, not on the printed/PDF copy.
3. V174 was edited in place as you said, so any database that already ran the old V174 (400000/100) must be rebuilt or fixed by hand; only disposable databases ran it.
4. Three new Khmer strings are AI drafts, listed in `KHMER_STRINGS_REVIEW.md`.
5. Hold-time check unchanged (decision 4); old apps in ENFORCE do not delete sent tickets (decision 7).
6. The backup rule: this time every file was backed up before editing (including ARB and generated files).

## 8. Decisions for you

- Do you want a per-method refund choice in the apps (disclosure 1)?
- Print the VOIDED note on the printed copy too?
- Review the three Khmer drafts.

## 9. Your next steps

1. Review this report and the Khmer drafts.
2. Commit using `release-prep/ROLES_COMMIT_PLAN.md` when you are ready.
3. Roll out new apps to every device, then switch to ENFORCE.
