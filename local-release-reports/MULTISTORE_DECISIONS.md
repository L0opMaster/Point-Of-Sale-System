# Multi-store decisions (apply to all later steps)

Recorded from the owner's answers after `MULTISTORE_STEP1_AUDIT.md`.

1. **One company, several branches.** Staff, customers and the product catalogue are shared across stores.
2. **A POS device is fixed to its register's store.** No runtime store switch on POS. Owners/managers may switch the *view* on mobile and in reports.
3. **Employees are company-wide with store memberships.** Payroll is company-wide with an optional store tag.
4. **Store-scope rules ship in AUDIT mode first** (log, do not block), using the existing audit/enforce setting. Switch to ENFORCE after memberships are backfilled and the logs are reviewed.
5. **One currency and one tax setting for the company.**
6. **Invoice numbers: per-store prefix and counter.** Old invoices keep their numbers.
7. **Customer credit is shared across stores.** Each transaction records its store.
8. **Same prices in every store** for now.
9. **Permissions:** creating stores/registers and binding devices = `STORE_MANAGE`. Store memberships = `USERS_MANAGE`.

## Added in Step 3: one store-resolution order (applies to every store-resolving path)

10. A request that needs a store resolves it in this order, and stops at the first that applies:
    1. the store **sent** by the client (always checked: AUDIT logs a store the caller may not use, ENFORCE refuses it);
    2. the **bound device's** store (device -> register -> store);
    3. the user's **single permitted store** (their only active membership);
    4. the **only store in the database** (exactly one `stores` row; the table has no "active" flag, so every row counts) - logged as `STORE_FALLBACK_ONLY_STORE`, so a one-store shop keeps working before memberships are backfilled;
    5. otherwise **400 "choose a store"**.
    Never store 1 and never "the first store" when two or more stores exist.
11. Apps show a **store picker only** when the user can use more than one store and no device store applies; the default is the device store, else the last used store.

## Added in Step 4

12. During AUDIT, a `REPORTS_VIEW` manager with no store assigned may still see all receipts. Once memberships are backfilled, every non-owner sees only assigned stores (ENFORCE checklist item).
13. Every POS device must be bound to a register; there is no store picker on POS report/receipt screens. Owners/managers switch store on mobile.
14. OWNER lists and can use every store.
15. Switch to ENFORCE only after: memberships backfilled, then 1-2 weeks with no unexpected `STORE_SCOPE_VIOLATION` rows.
16. Finance data (expenses, other income, payroll, payables) gets a nullable store tag in a later step (NULL = company-wide).

## Added in Step 5

17. Unassigned open tickets are never auto-voided. Managers see them in a "Needs a store" list, highlighted after a configurable number of hours (default 4), and assign a store.
18. A QR code belongs to a table, and a table belongs to a store: QR orders get the table's store on arrival.

## Added in Step 6

19. **Stock for an order is its table's store.** A QR or waiter order is checked against the stock of the store of its table (not the sum of all stores), and an open order reserves stock only in its own store. A table with no store keeps today's behaviour (the check is skipped when the shop has several stores) and is logged (`TABLE_WITHOUT_STORE`).
20. **Catalogs show one store's stock:** the store sent, else the table's (`tableId` / `tableToken`), else the caller's own (bound device -> register -> store, or their single membership); a caller with several stores (or none) still sees every store together. A POS register therefore shows its own store's stock.
21. **The live feed (`/ws/qr-orders`) is per store.** A connection's store is the one it sends (`?storeId=`, checked), else its device's, else its single membership, else the only store. An order or kitchen event goes only to connections of its store (the order's, else its table's, else its shift's). A connection with no identifiable store, and an event with no store, get everything in AUDIT (logged) and nothing in ENFORCE (logged). Catalog-changed events still go to everyone. A one-store database filters nothing.
22. **A table bill is paid into a shift of the table's store.** Paying, crediting or combining a table of another store is a `STORE_SCOPE_VIOLATION` (AUDIT logs and allows; ENFORCE 403), and so is taking the money into a shift of another store.

## Added in Step 7

23. OWNER and all-stores users' unbound realtime screens receive every store's events in ENFORCE; other unidentified connections receive nothing.
24. Held tickets that carry a store are stock-checked against that store (same as single-store shops).
25. POS keeps relying on device binding; the waiter app sends `tableId`; the QR menu sends `tableToken`.
26. Settings have three levels: company, store, device. A store value overrides the company value; empty means "use the company value".

## Added in Step 8

27. Company-level limits (discount, cash-out, refund, alert hours, held-ticket timeout, require-shift) can only be changed by users with access to every store, wherever they are edited. Other settings keep SETTINGS_MANAGE.
28. All receipt types (printed 58 / 80 mm / A4, PDF, email) use the sale's store header (name, address, phone, tax-id line when set, footer). A caller whose store is not known keeps the company header, and it is logged.

## Added in Step 9

29. Invoice / receipt numbers: each store has its own prefix and counter. A single-store shop keeps its exact current format and continues its current sequence. Old documents keep their numbers.
30. Unused company printer fields (`receiptPaperWidth`, `kitchenPrinterName`, `invoice_settings.printer_*`) are hidden from the settings screens; their columns stay.

## Added in Step 10

31. Document numbers never change after issue: the year in derived numbers comes from the document's creation date, not the display date.
32. Prefixed numbers are one running sequence per prefix (no yearly reset). Before opening a second store, the owner sets a friendly prefix per store (checklist item 4g).
33. Finance rows carry a nullable store tag: NULL = company-wide. Company-wide costs are shown separately in per-store P&L, never auto-allocated.

## Added in Step 11

34. Company-wide finance rows left by V180 stay company-wide; all-stores users can re-tag a row by editing it. No bulk re-tag tool.
35. Totals on finance screens (month totals, summaries) follow the selected store, the same as the lists.
36. Z-reports are per store (and per register where the data allows), with their own counter per store.

## Added in Step 12

37. Z numbers reset each year (the year is in the number); invoice numbers run on unbroken.
38. Each store gets a daily close summary combining all its registers' Z-reports for the day.
39. The POS stays fixed to its register's store (decision 2). The store switcher is for mobile (owner/managers with several stores) and for report screens of all-stores users.
