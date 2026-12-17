# Switching store scope from AUDIT to ENFORCE - checklist

Decisions: `local-release-reports/MULTISTORE_DECISIONS.md` (4, 12, 15). Store-scope rules (purchasing, receipts, shifts, reports, held
tickets) ship in **AUDIT** mode: a store the caller may not use is allowed and logged as `STORE_SCOPE_VIOLATION`. **ENFORCE** refuses it
(403) or narrows the list. Switching is one setting (`system_settings.security.enforcement_mode`), done by an administrator, never by a migration.

Run `release-prep/multistore_enforce_readiness_readonly.sql` (SELECT only) at each step.

## Before switching

1. **Every POS device is bound to a register** (decision 13). Query 3: "devices with no register" is 0.
2. **Memberships are backfilled** (decision 4): query 1 returns no rows for every role except OWNER. Grant stores with the memberships screen /
   `USERS_MANAGE`. A manager (`REPORTS_VIEW`) with no store stops seeing other stores' receipts and reports at ENFORCE (decision 12);
   from then on every non-owner sees only assigned stores.
3. **Rows with no store are placed** (query 3 / 3b / 3c / 3d / 3g): open held tickets, predefined slots, tables and reservations with no store are
   assigned (the "Needs a store" list in the POS and mobile apps, or `PUT /api/tables/{id}/store`). Until then only owners and managers can open them.
   Unassigned open tickets are never auto-voided (decision 17); they are highlighted after `business_settings.unassigned_ticket_alert_hours` (default 4).
   Query 3e/3f must return no rows.
4. **Observe for 1-2 weeks** in AUDIT (decision 15): query 2/2b show no *unexpected* `STORE_SCOPE_VIOLATION` records. Each remaining record
   is explained (a real cross-store action by an owner/manager is fine) or its cause fixed (a missing membership, an unbound device).
   `STORE_FALLBACK_ONLY_STORE` notices are expected only in a one-store shop; in a multi-store shop they must be 0.
4b. **Kitchen displays, POS and waiter devices can be told apart by store** (decision 20): every kitchen display / POS that listens to the live
   feed (`/ws/qr-orders`) signs in on a device bound to a register of its store, or as a user with exactly one store membership. In AUDIT, look for
   `STORE_SCOPE_VIOLATION` rows whose detail starts `realtime feed:` - "connection of X has no identifiable store" means that screen would receive
   NOTHING in ENFORCE; "has no store" means an order or table with no store (place it). Owners watching one branch connect with `?storeId=`.
4c. **Waiter and QR-menu catalogs**: a waiter account has one store membership (or uses a bound device), so the catalog shows its store's stock;
   the QR menu shows per-branch availability only once the app sends the table token with the product request (see the Step 6 report).
4d. **Per-store settings**: after V178 every store inherits the company values (no change). Where a store should differ, set it in
   Settings -> "Company & store settings" (or `PUT /api/settings/stores/{id}`); `store_settings` shows what is overridden. Editing another store's
   settings, or the company's without access to every store, is a `STORE_SCOPE_VIOLATION` in AUDIT and a 403 in ENFORCE.
4e. **Receipts and printers**: every receipt type (printed, PDF, email) takes the sale's store header. A `RECEIPT_HEADER_WITHOUT_STORE` notice
   means a till printed the company header because its store was unknown (an unbound device, or a user of several stores who has not picked one):
   bind the device to a register. Printers are configured on each device (see the Step 8 report); nothing store-wide to set.
4f. **Document numbers**: in a shop with several stores every store except the busiest one got a default prefix `S<store id>-` (migration V179); the busiest keeps today's format. Set the prefixes you want in Company & store settings **before the first receipt is issued** if the defaults are not wanted (a changed prefix only affects new documents). Check that no two stores share a prefix (the database refuses it).
4g. **Set a friendly invoice prefix for every store BEFORE opening a second store** (decision 32): Company & store settings -> the store -> "Document number prefix" (for example `RIV-`, `MNT-`). The default `S<id>-` works but reads badly on a receipt. A prefix is one running sequence (no yearly reset); changing it later affects only new documents.
4h. **Z Reports and end-of-day snapshots per store** (decision 36): after V181 the store that produced the most Z Reports keeps `Z-yyyy-nnnnnn`; every other store numbers `<its prefix>Z-yyyy-nnnnnn` from its own counter (set the prefix first, item 4g, or it falls back to `S<id>-`). Run the owner end-of-day once per day as an all-stores user: it now makes one snapshot per store plus a company total. Snapshots made before V181 stay company-wide.
5. The OWNER account list is right (an owner may use every store, decision 14).
6. A database backup exists and the rollback is known: set the setting back to `AUDIT` (immediate, no restart).

## Switching and watching

7. Set `security.enforcement_mode` to `ENFORCE` in a quiet hour. Keep a manager on hand to assign stores.
8. Watch query 2 for the first day: any `mode = 'ENFORCE'` record is a person who was refused - find out why (missing membership, wrong device).
9. If a legitimate flow is blocked and cannot be fixed quickly, set the mode back to `AUDIT`, fix, and repeat from step 4.

## Not covered by this switch

Finance data (expenses, other income, payroll, payables) has no store yet (decision 16); per-store settings come in later steps.
