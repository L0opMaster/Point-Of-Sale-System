# Task Checklist: Costing Alignment & Mobile Parity

Source plan: `tasks/plan.md`

---

## Phase 1: Mobile Notifications & Checkout Print Bill (`frontend_flutter_mobile_app`)

- [x] **Task 1: Port live `ORDER_ACCEPTED` / `ORDER_REJECTED` notification sync & catch-up reconciliation to Mobile**
  - **Description:** Update Mobile's QR/Waiter event parser and notification provider so when Device A accepts/rejects an order, Device B immediately drops it via WebSocket (`ORDER_ACCEPTED`/`ORDER_REJECTED`) AND reconciles stale items on reconnect or manual refresh (`_fetchSeq`, `_resolvedSaleIds`, `$saleId|${type.name}` dedupeKey, reload `heldTicketProvider`, decrement `unreadCount`).
  - **Acceptance criteria:**
    - [x] `QrOrderEventType` parses `ORDER_ACCEPTED` and `ORDER_REJECTED` instead of `unknown`.
    - [x] Live `ORDER_ACCEPTED`/`ORDER_REJECTED` events remove notifications by `saleId`, decrement `unreadCount`, and reload held tickets.
    - [x] `_fetchMissedNotifications()` reconciles `state.notifications` against server pending IDs so stale items disappear on Refresh/Reconnect.
  - **Verification:**
    - [ ] `cd frontend_flutter_mobile_app && flutter test test/order_notifications_sync_test.dart test/qr_order_event_test.dart` passes.
  - **Dependencies:** None
  - **Files likely touched:** `frontend_flutter_mobile_app/lib/features/pos/models/qr_order_event.dart`, `providers/order_notifications_provider.dart`, `providers/qr_order_events_provider.dart`, `test/order_notifications_sync_test.dart`, `test/qr_order_event_test.dart`
  - **Estimated scope:** Medium (5 files)

- [x] **Task 2: Upgrade Mobile notification sheet (`_NotificationList`) with Refresh + Accept / Reject buttons**
  - **Description:** Add an explicit Refresh action button and Accept / Reject actions inside `register_page.dart`'s notification bottom sheet (`_NotificationList`) using existing `SaleService.acceptOrder` / `rejectOrder`, matching `frontend-flutter-pos` behavior.
  - **Acceptance criteria:**
    - [x] Refresh button invokes `orderNotificationsProvider.notifier.refresh()` and reconciles stale orders.
    - [x] Tapping Accept/Reject calls backend API, handles 409/already-handled gracefully, removes notification locally, and reloads held tickets.
  - **Verification:**
    - [ ] Widget test in `test/order_notifications_sync_test.dart` passes.
  - **Dependencies:** Task 1
  - **Files likely touched:** `frontend_flutter_mobile_app/lib/features/pos/screens/register_page.dart`, `frontend_flutter_mobile_app/test/order_notifications_sync_test.dart`
  - **Estimated scope:** Small (2 files)

- [x] **Task 3: Add pre-charge "Print Bill" action to Mobile `PaymentPage`**
  - **Description:** Expose a pre-charge **Print Bill** button on `PaymentPage` (supporting both normal cart and `_isSession` single-table checkouts) printing an unpaid bill (`isBill: true`, `paidAmount: 0`) before charging.
  - **Acceptance criteria:**
    - [x] `PaymentPage` renders `payment-print-bill` before payment for both cart and active session checkouts.
    - [x] Tapping `Print Bill` calls `PrintService` with an unpaid bill preview (`paidAmount == 0`, `isBill == true`) without charging the sale.
  - **Verification:**
    - [ ] `cd frontend_flutter_mobile_app && flutter test test/payment_page_test.dart test/session_card_test.dart` passes.
  - **Dependencies:** None
  - **Files likely touched:** `frontend_flutter_mobile_app/lib/features/pos/screens/payment_page.dart`, `frontend_flutter_mobile_app/test/payment_page_test.dart`
  - **Estimated scope:** Small (2 files)

### Checkpoint: After Tasks 1–3
- [x] Mobile notification & payment tests pass (`flutter analyze` 0 errors on touched files).

---

## Phase 2: Mobile `.xlsx` Excel Export (`frontend_flutter_mobile_app`)

- [x] **Task 4: Add Mobile `ReportFileSaver` and `commonExportExcel` localization**
  - **Description:** Create `report_file_saver.dart` for `frontend_flutter_mobile_app` (saving `.xlsx` files via Downloads/Documents + mobile share/save dialog and `downloadFileOnWeb` on web) and add `commonExportExcel` to `app_en.arb` and `app_km.arb` + `flutter gen-l10n`.
  - **Acceptance criteria:**
    - [x] `reportFileSaverProvider` saves valid `.xlsx` bytes cleanly without crashing on Android, iOS, Desktop, or Web.
    - [x] `commonExportExcel` localized in English (`"Export Excel"`) and Khmer.
  - **Verification:**
    - [x] `cd frontend_flutter_mobile_app && flutter gen-l10n && flutter analyze lib/features/reports/services/report_file_saver.dart` clean.
  - **Dependencies:** None
  - **Files likely touched:** `frontend_flutter_mobile_app/lib/features/reports/services/report_file_saver.dart`, `lib/l10n/app_en.arb`, `lib/l10n/app_km.arb`
  - **Estimated scope:** Small (3 files)

- [x] **Task 5: Build `MobileReportExcelBuilder` & wire Cost / Financial / Finance Screens**
  - **Description:** Port `PosReportExcelBuilder` into `frontend_flutter_mobile_app/lib/features/reports/services/report_excel_export_service.dart` (reusing `ExcelWorkbook` from `pos_core_commons`) and wire Excel export into `CostReportScreen` (`ProfitLossScreen`, `IncomeReportScreen`, `CogsReportScreen`, `PurchaseCostScreen`) and `FinanceEntriesScreen` (with `ReportsAccess.canExport*` checks where applicable).
  - **Acceptance criteria:**
    - [x] Every cost report (`Profit & Loss`, `COGS`, `Purchase Cost`, `Income`) and `FinanceEntriesScreen` (`Expenses`, `Other Income`) has a working Export Excel action generating valid OOXML `.xlsx`.
  - **Verification:**
    - [x] `cd frontend_flutter_mobile_app && flutter test test/cost_reports_test.dart test/finance_entries_test.dart test/mobile_report_excel_export_test.dart` passes.
  - **Dependencies:** Task 4
  - **Files likely touched:** `frontend_flutter_mobile_app/lib/features/reports/services/report_excel_export_service.dart`, `widgets/cost_report_screen.dart`, `screens/{profit_loss,income_report,cogs_report,purchase_cost}_screen.dart`, `features/finance/screens/finance_entries_screen.dart`, `test/mobile_report_excel_export_test.dart`
  - **Estimated scope:** Large — split `Cost/Finance` (Task 5) cleanly from remaining Sales/Inventory/Shift screens (Task 6).

- [x] **Task 6: Wire Mobile Excel Export into Daily, Sales Breakdowns, Inventory Movements & Shift & Cash**
  - **Description:** Add Excel export builders & toolbar buttons to `DailyReportScreen` (in `reports_hub_screen.dart`), `SalesSummaryReportScreen`, `SalesReportScreen`, `SalesByItemScreen`, `CategoryPerformanceScreen`, `CashierPerformanceScreen`, `PaymentMixScreen`, `SalesByModifierScreen`, `DiscountsScreen`, `TaxesScreen`, `TopProductsScreen`, `MonthlySalesScreen`, `StockMovementScreen`, `ShiftScreen`, and `ShiftHistoryScreen`.
  - **Acceptance criteria:**
    - [x] Every sub-feature under Mobile `Reports`, `Finance`, and `Shifts & Cash` exports a valid `.xlsx` workbook matching displayed filters.
  - **Verification:**
    - [x] `cd frontend_flutter_mobile_app && flutter test test/mobile_report_excel_export_test.dart test/reports_layout_test.dart test/shift_open_store_test.dart` passes.
  - **Dependencies:** Task 5
  - **Files likely touched:** `report_excel_export_service.dart`, Mobile report screens, `features/pos/screens/{shift_screen,shift_history_screen}.dart`, `test/mobile_report_excel_export_test.dart`
  - **Estimated scope:** Medium-Large (can be batched cleanly by screen group).

### Checkpoint: After Tasks 4–6
- [x] All Mobile Excel export, notification, payment, report, finance, and shift tests pass.

---

## Phase 3: Backend Costing, Purchasing Basis & Profit Mode (`backend-spring-boot`)

- [x] **Task 7: Fix silent `0` cost masking (`null` vs `0`) & `DeliveryNote` cost snapshotting**
  - **Description:** Add Flyway migration making `products.cost` nullable (or preserve explicit `null` for uncosted items), make `ProductRequest.cost` optional when uncosted, fix `SaleService.componentCost` so `product.cost == null` stores `cost_price_at_sale = null` (triggering `uncostedLines` honestly instead of fake `99.93%` margin), and snapshot line cost in `DeliveryNoteService.applyDelivery`.
  - **Acceptance criteria:**
    - [x] Selling a product whose `cost` is `null` leaves `cost_price_at_sale = null` and increments `uncostedLines` & `uncostedRevenue` in COGS & P&L.
    - [x] Goods Receipt (`GRN`) on an uncosted item populates `products.cost` from the receipt `unitCost`.
    - [x] Pre-payment delivery via `DeliveryNoteService` records `costPriceAtSale`.
  - **Verification:**
    - [x] `./mvnw test -Dtest=*Sale*Cost*,*FinancialReport*,*DeliveryNote*` passes.
  - **Dependencies:** None
  - **Files likely touched:** `db/migration/V...sql`, `domain/Product.java`, `dto/ProductDtos.java`, `service/ProductService.java`, `service/SaleService.java`, `service/DeliveryNoteService.java`
  - **Estimated scope:** Medium (5–6 files)

- [x] **Task 8: Propagate ingredient costs on `ProductionService.completeOrder`**
  - **Description:** When a `ProductionOrder` completes, sum the weighted cost of consumed components (`componentQty * component.cost`) per net good output unit (`producedQty - wasteQty`) and fold into the output product's `products.cost` via `WeightedAverageCost.fold`.
  - **Acceptance criteria:**
    - [x] Completing a production order updates the finished output product's `cost` cleanly and safely ignores components with `null` cost (or flags appropriately).
  - **Verification:**
    - [x] `./mvnw test -Dtest=*Production*` passes.
  - **Dependencies:** Task 7
  - **Files likely touched:** `service/ProductionService.java`, backend production test file
  - **Estimated scope:** Small (2 files)

- [x] **Task 9: Add `profitMode` (`COGS` vs `PURCHASES`), `RECEIVED` default basis, & Inventory Context to `FinancialReportService`**
  - **Description:** Add `profitCalculationMode` (`COGS` or `PURCHASES`, default configurable in `BusinessSettings`), update `CostBasis.parse` default to `RECEIVED`, update `FinancialReportService.profitLoss` to support mutually exclusive `COGS` mode vs `PURCHASES` mode (never subtracting both COGS and Supplier Purchases together), and attach an informational `inventoryContext` block (`orderedValue`, `receivedValue`, `billedValue`, `paidValue`, `stockValuation`) to P&L responses.
  - **Acceptance criteria:**
    - [x] In `PURCHASES` mode, `cogs = 0` and supplier purchases (`RECEIVED`/`BILLED`/`PAID`) + daily purchases + operating expenses subtract cleanly with zero double-counting.
    - [x] In `COGS` mode, supplier purchases do not subtract from Net Profit, while `inventoryContext` reports PO/GRN/Valuation totals.
    - [x] `PurchaseCostReportService` defaults to `RECEIVED` when `costBasis` is omitted.
  - **Verification:**
    - [x] `./mvnw test -Dtest=*FinancialReport*,*PurchaseCost*` passes.
  - **Dependencies:** Task 7
  - **Files likely touched:** `domain/BusinessSettings.java`, `dto/FinancialReportDtos.java`, `service/CostBasis.java`, `service/FinancialReportService.java`, `controller/ReportController.java`
  - **Estimated scope:** Medium (5 files)

### Checkpoint: After Tasks 7–9
- [ ] Full backend test suite (`./mvnw test`) passes with zero regressions.

---

## Phase 4: Frontend P&L Mode & Parity Across POS, Web Admin, & Mobile

- [x] **Task 10: POS (`frontend-flutter-pos`) P&L Mode, Inventory Context card, & Company Setting**
  - **Description:** Update `report_models.dart`, `report_service.dart`, `CostReportScreen` / `ProfitLossScreen`, `PurchaseCostScreen` (`RECEIVED` default), `CompanySettings` (`profitCalculationMode`), `ItemManagementScreen` (nullable optional `Cost`), and `PosReportExcelBuilder`.
  - **Acceptance criteria:**
    - [x] Users can toggle `COGS (Item Cost)` vs `Purchases (Spend)` on Profit & Loss and see matching totals, `Inventory & Supplier Activity` summary card, and updated Excel export.
  - **Verification:**
    - [x] `cd frontend-flutter-pos && flutter test test/cost_reports_test.dart test/pos_report_excel_export_test.dart` passes.
  - **Dependencies:** Task 9
  - **Files likely touched:** `report_models.dart`, `report_service.dart`, `profit_loss_screen.dart`, `cost_report_screen.dart`, `report_excel_export_service.dart`
  - **Estimated scope:** Medium (5 files)

- [x] **Task 11: Web Admin (`admin_panel_flutter_web`) P&L Mode, Cost Adjust, COGS Warning, & `AdminReportExcelBuilder`**
  - **Description:** Add `COGS` vs `Purchases` toggle + `Inventory Activity` card on `ProfitLossScreen`, `RECEIVED` default on `PurchaseCostReportScreen`, incomplete-cost warning banner on `CogsReportScreen`, `Adjust cost` dialog on `ProductFormScreen` (+ nullable initial cost), `Supplier + Daily` toggle on `InventorySummaryScreen`, and updated Excel sheets.
  - **Acceptance criteria:**
    - [x] Web Admin displays identical P&L numbers, warnings, cost adjustments, and Excel exports as POS.
  - **Verification:**
    - [x] `cd admin_panel_flutter_web && flutter analyze && flutter test` passes cleanly.
  - **Dependencies:** Task 9
  - **Files likely touched:** `report_api.dart`, `profit_loss_screen.dart`, `remaining_reports_screen.dart`, `product_form_screen.dart`, `inventory_summary_screen.dart`, `report_excel_export.dart`
  - **Estimated scope:** Medium-Large (split if needed into Settings/Report + Product/Inventory edits).

- [x] **Task 12: Mobile (`frontend_flutter_mobile_app`) P&L Mode, Item Cost Polish, & `ReportsAccess` Export Gating**
  - **Description:** Bring Mobile `ProfitLossScreen`, `CostReportScreen`, `PurchaseCostScreen`, `ProductFormScreen` (nullable cost + `COST_VIEW` / `CATALOG_ITEMS_COST_ADJUST` gating), and `MobileReportExcelBuilder` to full parity with Phase 3 & Tasks 10–11.
  - **Acceptance criteria:**
    - [x] Mobile P&L supports `COGS` vs `Purchases` mode, displays `Inventory & Supplier Activity` card, enforces `ReportsAccess.canExport*` permissions, and exports matching `.xlsx` files.
  - **Verification:**
    - [x] `cd frontend_flutter_mobile_app && flutter test` passes cleanly.
  - **Dependencies:** Task 6, Task 9
  - **Files likely touched:** `report_models.dart`, `report_service.dart`, `cost_report_screen.dart`, `profit_loss_screen.dart`, `item_management_screen.dart`, `report_excel_export_service.dart`
  - **Estimated scope:** Medium (6 files)

---

## Phase 5: Hold & Held Ticket Local Caching & Live Cross-Device Sync

- [x] **Task 13: Held Ticket Local Snapshot Caching & Cross-Device Invalidation (`backend-spring-boot`, `frontend-flutter-pos`, `frontend_flutter_mobile_app`)**
  - **Description:** Keep held-ticket resume locks (`HOLD` ↔ `IN_PROGRESS`) uncached and transactional on the backend, while adding stale-while-revalidate local snapshot caching of fetched held tickets in POS & Mobile (`OfflineDatabase` on native + `WebOfflineCache` on Web, storing offline-only and read snapshots cleanly) and optionally broadcasting a lightweight `HELD_TICKETS_UPDATED` WebSocket signal when a ticket is held, resumed, split, merged, moved, or voided.
  - **Acceptance criteria:**
    - [x] Held tickets render immediately from local snapshot cache on open/reconnect and refresh cleanly from server in background (never letting stale cached `in_progress` tickets override fresh backend state).
    - [x] Offline-held tickets persist cleanly and reconcile after reconnect across both `frontend-flutter-pos` and `frontend_flutter_mobile_app`.
    - [x] Backend locking (`HeldTicketService` DB transactions) remains uncached so two terminals can never claim the same ticket.
  - **Verification:**
    - [x] Backend `./mvnw test -Dtest=*HeldTicket*` and POS/Mobile `held_ticket` / `offline` tests pass.
  - **Dependencies:** None (can run independently after checkpoint)
  - **Files likely touched:** `HeldTicketService.java` / `QrOrderBroadcastService.java`, `frontend-flutter-pos/lib/features/pos/services/held_ticket_service.dart`, `web_offline_cache.dart`, `frontend_flutter_mobile_app/lib/features/pos/services/held_ticket_service.dart`, tests.
  - **Estimated scope:** Medium (5–6 files)

### Checkpoint: Complete
- [x] Backend `./mvnw test` unit suite, POS tests, Web Admin `flutter test`, and Mobile `flutter test` all green (DB-backed `@SpringBootTest` integration suites require external `TEST_DB_HOST=127.0.0.1`).
