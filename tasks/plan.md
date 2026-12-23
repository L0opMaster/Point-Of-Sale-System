# Implementation Plan: Costing / P&L Alignment & Mobile Parity (Notifications, Checkout Print Bill, Excel Export)

## Overview
This plan addresses three connected goals across the **Backend (`backend-spring-boot`)**, **POS (`frontend-flutter-pos`)**, **Web Admin (`admin_panel_flutter_web`)**, and **Mobile App (`frontend_flutter_mobile_app`)**:
1. **Fix the Inventory ↔ Item Cost ↔ Purchase ↔ Profit & Loss flow** so shop owners never see fake `99.93%` gross margins from defaulted `0` item costs, never lose visibility of Supplier Purchase Orders (`GRN`) when using cash/purchase accounting, and never suffer `-9` double-counting (`COGS + Expense`).
2. **Fix Mobile Multi-Device Order Notifications & Checkout Print Bill** in `frontend_flutter_mobile_app` to match POS parity.
3. **Add `.xlsx` Excel Export to Mobile (`frontend_flutter_mobile_app`)** across all Reports, Finance, and Shift & Cash modules (reusing `ExcelWorkbook` from `pos_core_commons`).

## Architecture Decisions
1. **Mutually Exclusive P&L Accounting Modes (`profitMode`: `COGS` vs `PURCHASES`):**
   - **`COGS` (Accrual / Inventory mode):** Subtracts frozen `sale_lines.cost_price_at_sale` + Operating Expenses (`Expenses`, `Payroll`, `Employee Expenses`). Excludes Supplier POs/GRNs and stocked Daily Purchases from profit subtraction, and instead displays an informational **Inventory & Supplier Activity** context panel (*Ordered / Received / Billed / Paid / Current Stock Valuation*).
   - **`PURCHASES` (Spend vs Earn / Cash mode):** Hides/zeros `COGS` so double-counting is impossible, and subtracts **Supplier Purchases (`RECEIVED` GRNs or `BILLED` invoices)** + **Daily Purchases** + **Operating Expenses** directly from Revenue + Other Income.
   - Configured as default in `BusinessSettings.profitCalculationMode` (with a period toggle chip on POS, Web Admin, and Mobile Profit & Loss screens).
2. **Eliminate Silent `0` Cost Fallback (`cost = null` vs `cost = 0`):**
   - Allow an item's `cost` to be nullable/explicitly unknown (`null`) when created without entering a buy cost, and stop `SaleService.componentCost` from silently replacing `null` with `BigDecimal.ZERO`.
   - When `cost_price_at_sale` is `null` or `0` on a `trackInventory` / `purchasable` item sold without a recorded receipt cost, `SaleFinancials` increments `uncostedLines` / `uncostedRevenue` so POS, Web Admin, and Mobile P&L/COGS screens prominently show the incomplete-cost warning.
3. **`Purchase Cost` Default Basis = `RECEIVED`:**
   - Change `CostBasis.parse` default and frontend report defaults from `BILLED` to `RECEIVED` until Supplier Invoice / Bill & Payment screens are built in the UIs (since PO → Receive Goods `GRN` is currently the active purchasing workflow in POS, Web Admin, and Mobile).
4. **Shared Excel Workbook (`pos_core_commons`):**
   - Mobile (`frontend_flutter_mobile_app`) already depends on `../packages/pos_core_commons` and `path_provider`. Reuse `ExcelWorkbook` directly; save/share `.xlsx` bytes on Android/iOS via platform file save / share sheet and Downloads on desktop.

## Task List

### Phase 1: Mobile Parity — Real-Time Order Notifications & Pre-Charge Print Bill
- [ ] **Task 1:** Port `ORDER_ACCEPTED` / `ORDER_REJECTED` live sync & catch-up reconciliation to Mobile notifications (`qr_order_event.dart`, `order_notifications_provider.dart`, `qr_order_events_provider.dart`) + tests.
- [ ] **Task 2:** Add Refresh + Accept / Reject interactive actions to Mobile's `_NotificationList` bottom sheet in `register_page.dart` + tests.
- [ ] **Task 3:** Add pre-charge **Print Bill** button on Mobile `PaymentPage` (for cart & single-session checkouts, matching POS pattern) + tests.
- **Checkpoint:** Mobile notification & checkout widget tests pass (`flutter analyze` + focused `flutter test`).

### Phase 2: Mobile `.xlsx` Excel Export (Reports, Finance, Shift & Cash)
- [ ] **Task 4:** Create Mobile `ReportFileSaver` (`report_file_saver.dart`) supporting Android/iOS share/save & desktop Downloads, add `commonExportExcel` l10n (`app_en.arb` / `app_km.arb`), and regenerate l10n.
- [ ] **Task 5:** Build `MobileReportExcelBuilder` (`report_excel_export_service.dart`) and wire Excel export into `CostReportScreen`, `ProfitLossScreen`, `IncomeReportScreen`, `CogsReportScreen`, `PurchaseCostScreen`, and `FinanceEntriesScreen`.
- [ ] **Task 6:** Wire Excel export into `ReportsHubScreen` (`DailyReportScreen`), `SalesSummaryReportScreen`, `SalesReportScreen`, breakdown report screens (`SalesByItem`, `CategoryPerformance`, `CashierPerformance`, `PaymentMix`, `SalesByModifier`, `Discounts`, `Taxes`, `TopProducts`, `MonthlySales`, `StockMovement`), and Shift & Cash (`ShiftScreen`, `ShiftHistoryScreen`) + tests.
- **Checkpoint:** Mobile Excel unit & widget tests pass (`flutter analyze` clean on all new/edited files, full mobile report/finance/shift test suite passes).

### Phase 3: Backend Accounting & Costing Integrity (`backend-spring-boot`)
- [ ] **Task 7:** Fix `uncostedLines` masking (`SaleService.componentCost`, nullable `Product.cost` / migration, optional `cost` in `ProductDtos`) & add `DeliveryNoteService.applyDelivery` cost snapshotting + unit tests.
- [ ] **Task 8:** Propagate ingredient recipe costs into finished good `Product.cost` on `ProductionService.completeOrder` + unit tests.
- [ ] **Task 9:** Default `CostBasis` to `RECEIVED`, add `BusinessSettings.profitCalculationMode` (`COGS` vs `PURCHASES`), and update `FinancialReportService.profitLoss` to support mutually exclusive `COGS` vs `PURCHASES` mode + `inventoryContext` block (`ordered`, `received`, `billed`, `paid`, `stockValuation`) + integration tests.
- **Checkpoint:** Backend `./mvnw test` passes with 0 failures on purchasing, production, sale costing, and financial report tests.

### Phase 4: Frontend P&L Mode, Cost Basis, & Cross-App Parity (POS, Web Admin, Mobile)
- [ ] **Task 10:** Update POS (`frontend-flutter-pos`) P&L (`ProfitLossScreen`, `CostReportScreen`, `PurchaseCostScreen`, `CompanySettings`, `PosReportExcelBuilder`) to support `profitMode` (`COGS` vs `PURCHASES`), `RECEIVED` default basis, Inventory Context panel, and updated Excel sheets + tests.
- [ ] **Task 11:** Update Web Admin (`admin_panel_flutter_web`) P&L, COGS, Purchase Cost, Item Cost Adjust (`PUT /api/products/{id}/cost`), Inventory Summary toggle (`Supplier + Daily`), and `AdminReportExcelBuilder` parity + tests.
- [ ] **Task 12:** Update Mobile (`frontend_flutter_mobile_app`) P&L, COGS, Purchase Cost, Item Form nullable cost / `ReportsAccess` export gating, and `MobileReportExcelBuilder` parity + tests.

### Phase 5: Hold & Held Ticket Local Snapshot Caching & Cross-Terminal Sync
- [ ] **Task 13:** Add local snapshot caching + offline/Web support for held tickets (`OfflineDatabase` / `WebOfflineCache`) and lightweight WebSocket `HELD_TICKET_UPDATED` invalidation across terminals (without caching mutable lock state on the backend) + tests.
- **Checkpoint (Complete):** All packages (`pos_core_commons`, `backend-spring-boot`, `frontend-flutter-pos`, `admin_panel_flutter_web`, `frontend_flutter_mobile_app`) pass static analysis and test suites.

## Risks and Mitigations
| Risk | Impact | Mitigation |
|------|--------|------------|
| DB schema migration for nullable `products.cost` (`NOT NULL` currently) | High | Use additive Flyway migration `ALTER TABLE products ALTER COLUMN cost DROP NOT NULL` cleanly or keep legacy `0` migration safe; check existing migrations in `backend-spring-boot/src/main/resources/db/migration` first. |
| Existing reports/tests expecting `includeDailyPurchases = true` default on `/api/reports/profit-loss` | High | Keep backward compatibility: default `COGS` mode respects `includeDailyPurchases` if `profitMode` param is omitted unless explicitly configured in `BusinessSettings`, OR test & update existing controller tests carefully. |
| Android/iOS Excel file saving UX vs Desktop browser download | Med | Use `Printing.sharePdf` / share sheet or app Documents/Downloads save with clear snackbar path on Mobile (`path_provider` + `printing` share or `share_plus` check — stay within existing dependencies in `pubspec.yaml`!). |

## Open Questions
1. For **nullable vs `0` item `cost`**: should an item created without filling `Cost` default to `null` ("Uncosted — triggers warning in COGS mode") while still letting a merchant explicitly enter `0` if an item genuinely costs `0` (e.g. tap water / promo service)?
2. For **`Purchase Cost` & `PURCHASES` mode**: when counting Supplier Purchases in spending, should the default figure be **Goods Received (`RECEIVED`)** (matches what staff actually enter in PO → Receive Goods today) until Supplier Bills/Payments get a UI screen?
3. Should **`frontend_flutter_mobile_app`'s Purchase Mode** apply the same default `profitCalculationMode` setting from `Company Settings`, synced across Backend, POS, Web Admin, and Mobile?
4. For **Task 13 (Hold & Held Ticket)**: Do you want (a) **local read-snapshot caching** for instant UI load + offline fallback (including Flutter Web) while keeping live server resume locks, (b) **live WebSocket updates** when another device holds/resumes/voids a ticket, or (c) **server-side short caching** (note: backend deliberately avoids caching `/api/pos/open-tickets` so two terminals never double-resume the same ticket)?
