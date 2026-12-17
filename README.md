# KAKNNEA POS — Complete Multi-Store Retail & Restaurant Platform

KAKNNEA POS is an integrated point-of-sale and store-operations platform built for **restaurants, cafés, minimarts, and multi-branch retail businesses**. It brings counter checkout, table/kitchen workflows, QR self-ordering, customer & barcode companion screens, inventory purchasing, financial controls, and multi-store back-office management together on one unified backend.

---

## Why We Built It (Problems This System Solves)

Retailers and hospitality venues commonly run into painful operational gaps when stitching together disconnected tools:

1. **Disjointed Front-of-House & Back-of-House Operations**
   - *Problem:* Cashiers, waiters, kitchen staff, customer screens, and managers use separate tools, causing delayed orders, missed kitchen tickets, and double entry.
   - *How KAKNNEA solves it:* One central Spring Boot + MySQL platform drives all 8 Flutter client apps in real time via REST APIs and dedicated WebSockets (`/ws/qr-orders`, `/ws/customer-display`, `/ws/scanner`, `/ws/catalog`).

2. **Internet Outages Stopping Checkout**
   - *Problem:* Shop floors stop taking payments whenever Wi-Fi or ISP connectivity drops.
   - *How KAKNNEA solves it:* Desktop POS and Mobile POS cache store catalogs, taxes, payment methods, and customers locally in SQLite (`kaknnea_pos_offline.db`), support offline **Quick PIN** staff unlock, print offline receipts immediately, and replay queued sales automatically in FIFO order with idempotency protection once internet returns.

3. **Revenue Leakage, Unauthorized Discounts & Unaudited Cash**
   - *Problem:* Uncontrolled voids, refunds, price overrides, and uncounted cash drawers create shrinkage and unclear end-of-day totals.
   - *How KAKNNEA solves it:* Strict terminal binding (`X-Terminal-Id` / `X-Register-Id`), shift-based drawer accountability (opening float, cash in/out, X/Z reports), role-based permissions, manager approval workflows, and immutable audit trails.

4. **Stock Drift, Waste & Expired Inventory**
   - *Problem:* Businesses oversell items, miss reorder points, or sell expired batches because sales and purchasing aren't tied together.
   - *How KAKNNEA solves it:* Full procure-to-sale lifecycle (suppliers, RFQs, purchase orders, goods receipts, supplier invoices/payments, stock transfers between branches, production/recipes, unit conversions, and FEFO expiry-aware batch stock deduction).

5. **Multi-Branch Growth & Store-Type Differences**
   - *Problem:* A café, a restaurant, and a minimart do not need the same screens, and branch staff shouldn't accidentally view or edit another branch's data.
   - *How KAKNNEA solves it:* Store-scoped access rules (`OWNER` / top management across all stores vs branch-locked staff) paired with store-type feature flags (`StoreType`) that dynamically enable or hide modules like tables, kitchen display, or QR ordering.

6. **Local Hardware & Bilingual Usability (English / Khmer, USD / KHR)**
   - *Problem:* Many POS systems break Khmer Unicode formatting on thermal printers or slow down cashiers switching currencies.
   - *How KAKNNEA solves it:* Built-in bilingual English & Khmer UI, dual USD/KHR pricing and change calculation with frozen sale-time exchange rates, plus ESC/POS thermal (USB, Windows raw spooler, Wi-Fi, Bluetooth) and A4 PDF printing that renders Khmer cleanly.

---

## How the System Fits Together

```text
                    +-------------------------------------------+
                    |      backend-spring-boot (Java 25)        |
                    |   REST APIs + Auth/RBAC + MySQL/Flyway    |
                    | WebSockets: Orders, KDS, Display, Scanner |
                    +---------------------+---------------------+
                                          |
        +----------------+----------------+----------------+----------------+
        |                |                |                |                |
        v                v                v                v                v
  Desktop POS       Mobile POS     Admin Web Panel    Waiter App       QR Menu Web
 (Counter/Staff)  (Phone/Tablet)    (Back Office)   (Floor/Tables)  (Self-Ordering)
        |
        +---> Customer Display App  (Live cart, totals & QR via WebSocket)
        +---> Barcode Scanner App   (Phone camera relays barcodes via WebSocket)
        +---> Kitchen Display (KDS) (WAITING / COOKING / FINISHED ticket board)
```

---

## Applications & Modules in This Workspace

| Folder | Role | Who Uses It & What It Does |
| :--- | :--- | :--- |
| [`backend-spring-boot/`](backend-spring-boot) | Central Server (Spring Boot 3.5, Java 25, MySQL) | Single source of truth for auth, permissions, stores, registers, shifts, sales/payments, loyalty, inventory/purchasing, reports, offline sync, and real-time WebSocket events. |
| [`frontend-flutter-pos/`](frontend-flutter-pos) | Desktop / Tablet POS (Flutter) | Full cashier workstation: fast selling, modifiers, discounts, split/credit/multi-currency checkout, held tickets, shifts (X/Z), printing, offline mode, and store management. |
| [`frontend_flutter_mobile_app/`](frontend_flutter_mobile_app) | Mobile POS (Flutter — Android / iOS) | Portable English/Khmer POS & manager companion with Bluetooth/Wi-Fi receipt printing, A4 PDF reports, inventory tools, and offline checkout/sync. |
| [`admin_panel_flutter_web/`](admin_panel_flutter_web) | Back-Office Admin Panel (Flutter Web) | Dedicated web portal for owners, admins, and accountants to manage stores, employees, roles/permissions, items, reports, and system policies without device binding. |
| [`frontend_flutter_waiter_order/`](frontend_flutter_waiter_order) | Waiter Order App (Flutter) | Mobile floor-staff app for table selection, dining orders, sending items to the kitchen, and monitoring live ticket status. |
| [`frontend_flutter_displayscreen_kitchen/`](frontend_flutter_displayscreen_kitchen) | Kitchen Display System / KDS (Flutter) | Live kitchen ticket board grouped by `WAITING`, `COOKING`, and `FINISHED`, with Khmer-safe kitchen slip printing. |
| [`frontend_flutter_customer_screen/`](frontend_flutter_customer_screen) | Customer-Facing Screen (Flutter) | Pairs with POS to show customers live cart items, discounts, totals, and payment QR codes in real time. |
| [`frontend_flutter_barcode_scanner/`](frontend_flutter_barcode_scanner) | Wireless Barcode Scanner (Flutter) | Uses a phone camera to scan product barcodes and stream them straight into the cashier's POS cart. |
| [`frontend_flutter_qr_menu/`](frontend_flutter_qr_menu) | QR Table Menu (Flutter Web) | Customer self-service web menu opened by scanning a table QR code (`/table/:token`) to browse items and place table orders. |
| [`packages/pos_core_commons/`](packages/pos_core_commons) | Shared Core Package (Dart) | Common primitives shared across client apps: terminal identity, JWT expiration checks, permission constants, store scoping rules, and feature gating. |
| [`arch/`](arch) | Docs, Plans & Scripts | Architecture dossiers, offline design specs, QA reports, release prep docs, deployment helpers, and QA runner scripts. |
| [`uploads/`](uploads) | Media Assets | Local storage for uploaded product/receipt images. |

---

## Key Capabilities Across the Platform

- **Point of Sale & Checkout:** Categories, variants/modifiers, fractional units, barcode scanning, held tickets, customer attachment, loyalty points & rewards, invoice/line discounts, split tenders, credit (pay-later) sales, refunds, voids, and restores.
- **Hospitality & Floor Workflows:** Dining tables, table transfers, reservations, multi-round dining sessions, waiter ordering, public QR menus, and real-time Kitchen Display System updates.
- **Offline-First Selling (POS & Mobile):** Local SQLite cache + catalog warmup, salted/locked offline Quick PIN login, offline checkout with local stock deduction, full receipt snapshot reprints, and automatic queued sync (`POST /api/pos/offline-sync/sales`) with conflict isolation.
- **Inventory & Supply Chain:** Multi-unit conversions, purchase RFQs -> POs -> Goods Receipts -> Supplier Invoices/Payments, stock transfers, daily purchases, production batches, and FEFO expiry enforcement.
- **Finance & Accountability:** Cash drawer tracking, expenses & other income, shift X/Z reports, sales/profit-loss/purchase/tax reports (A4 PDF export), and complete order/role audit logs.
- **Security & Governance:** Signed short-lived WS tickets, encrypted device secret & PIN storage (`flutter_secure_storage`), device enrollment & termination controls, Caffeine API rate limiting, and store-isolated RBAC permissions.

---

## Quick Test Commands & Module Docs

- **Backend tests:** `cd backend-spring-boot && mvn test -Dtest=OfflineSyncServiceTest`
- **Desktop POS tests:** `cd frontend-flutter-pos && flutter pub get && flutter test` ([Desktop README](frontend-flutter-pos/README.md))
- **Mobile POS tests:** `cd frontend_flutter_mobile_app && flutter pub get && flutter gen-l10n && flutter test` ([Mobile README](frontend_flutter_mobile_app/README.md))
- **Admin Web notes:** [`admin_panel_flutter_web/README.md`](admin_panel_flutter_web/README.md)
- **Architecture & QA Docs:** [`arch/`](arch)
