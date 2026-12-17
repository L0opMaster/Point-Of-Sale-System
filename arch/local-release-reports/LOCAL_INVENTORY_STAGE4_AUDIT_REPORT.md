# KAKNNEA — Stage 4: Inventory and Purchasing Audit

Date: 2026-10-14 · Scope: Spring Boot backend, Flyway V155/V156/V158/V159/V160, POS and mobile Flutter apps (Angular excluded).
Evidence base: source reading of the working tree, the Stage 1/3 test runs (backend 1,449 tests green after Stage 2), and one new test class written in this stage to demonstrate defects (`InventoryQuantityScaleIntegrationTest`, 4 of 7 tests red — see §3). **No production code was changed in this stage.** All DB work used the disposable container described in Stage 1.

## 1. Executive verdict

The inventory core is well engineered and well tested: row locks in a fixed order (product, then stock rows, lower store id first), sale deduction idempotency via `stock_applied` / `stock_deducted_quantity`, store resolution that refuses to guess, hybrid count model, transfer/production/purchasing concurrency tests, `ConfirmInvoiceAfterRefund` coverage (9 tests). 137 backend test classes pass, including 12 concurrency classes.

Two confirmed defects and two coupling risks remain, all about **precision and consistency of quantities across entry points**, plus one costing question that needs a product decision:

1. Only the sale path validates quantity scale (`QuantityMath`); every other inventory-moving entry point accepts any number of decimals and lets MySQL round silently (**confirmed by 4 red tests**).
2. Quantity columns have three different widths (stock 22,6 / sale 22,3 / documents 18,2), so a document and the stock ledger can disagree for the same operation.
3. The sale-path exactness rules (6 stock decimals) are only safe on a V160 schema; on the committed 2-decimal schema they would be silently rounded.
4. Weighted-average product cost mixes a global cost with per-store quantities (decision required).

No P0 was found.

## 2. Findings

### P1
| ID | Finding | Evidence |
|---|---|---|
| I-1 | **Silent rounding on non-sale quantity entry.** `InventoryService.stockIn/adjust/count`, `StockTransferService.create`, `PurchaseService.create`, and every purchasing line path (PO create `PurchasingWorkflowService.java:813-829`, RFQ `:855-866`, goods receipt `:423-478`, purchase return `:755-771`, direct supplier bill `:943-956`, bill from PO `:1127-1162`) validate only "greater than zero" (stock-in/transfer DTOs: `@DecimalMin`, e.g. `TransferDtos.java:19`, `InventoryDtos.java:47`). Nothing limits decimal places, so a value the target column cannot hold is rounded by the database. | New test `InventoryQuantityScaleIntegrationTest` run against the current schema (all of V1–V160 applied): stock-in `0.0000004` → **200** (stores 0, writes a movement); adjust `-0.0000004` → **200**; transfer `1.005` → **200** (line column holds 2 decimals, stock moves 1.005); PO line `0.005` → **200** (column 2 decimals). Controls (`2.123456`, `1.25`, `2.25`) correctly accepted. |
| I-2 | **Sale-path exactness depends on V160.** `QuantityMath` allows stock quantities with up to 6 decimals and entry quantities with 3; `SaleService` uses it in seven places (`:2891-2958`). The committed schema is `DECIMAL(18,2)` for `stock_items`, `stock_movements`, `sale_lines`… Selling 3 g of a kg-stocked product (0.003 kg) would be rounded to 0.00 by the database, i.e. a sale that deducts nothing. The measurement test `InventoryFractionalUnitPrecisionIntegrationTest` documents exactly this ("every quantity column is DECIMAL(18,2)"). | `QuantityMath.java:1-60`; `SaleService.java`; V160 header; `InventoryFractionalUnitPrecisionIntegrationTest` class comment. The SaleService hunks must therefore ship **only together with V160**. |
| I-3 | **Product cost: global value, per-store quantity.** `PurchaseService.java:130-134` and `PurchasingWorkflowService.java:1389-1391` compute `(oldCost × previousQty + unitCost × qty) / nextQty` where `previousQty` is the receiving store's stock; `Product.cost` is one value for all stores and feeds the COGS snapshot (`SaleService.snapshotLineCost`, `SaleLine.costPriceAtSale`). Receiving into an empty second store replaces the cost basis of units held elsewhere. | Code reading (not reproduced). **Needs a product decision:** (a) keep one global cost and weight by total on-hand across stores, or (b) introduce per-store cost. Not changed. |
| I-4 | **V160 was never run against data** (carried from Stage 1). | `V160…sql:1-30`; no test references it. Addressed in Stage 5. |

### P2
| ID | Finding | Evidence |
|---|---|---|
| I-5 | **Mixed column widths (matrix below).** Documents that drive stock (`StockTransferLine`, `PurchaseLine`, `PurchaseOrderLine`, `GoodsReceiptLine`, `PurchaseReturnLine`, `SupplierInvoiceLine`, `ProductionOrder*`, `ProductBundleComponent`) are `(18,2)`, while the stock they move is `(22,6)`. Widening them is a future migration; until then the input must be limited to 2 decimals (fix for I-1). | `domain/*` `@Column(precision…)` scan. |
| I-6 | **`Product.cost` is `DECIMAL(18,2)` and the weighted average is rounded to 2 decimals** (`divide(…, 2, HALF_UP)`). For a cheap stock unit (e.g. a gram priced at $0.004) the cost becomes 0.00 and COGS is understated. `SaleLine.costPriceAtSale` is `(18,4)`, so the snapshot cannot recover the lost precision. | `Product.java:94-95`; `PurchaseService.java:133`; `PurchasingWorkflowService.java:1390`. Existing semantics; needs a product decision. |
| I-7 | **Flutter clients.** Quantities are parsed with `double.tryParse` in all inventory screens (stock adjustments, transfers, purchase orders, receive goods, productions, recipes, counts) and sent as JSON numbers; there is no client-side decimal-place check, so the backend response is the only guard. Count/stock figures are displayed with at most two decimals (`inventory_count_format.dart: countFmt`), so a 3–6 decimal stock would look rounded. The helper is copy-pasted into both apps (`diff` shows they differ). | `frontend-flutter-pos/lib/features/inventory/**`, `frontend_flutter_mobile_app/lib/features/inventory/**`. Impact is latent while fractional quantities stay switched off. |
| I-8 | **Fractional support is incomplete in held-ticket split/merge, recurring invoices and the cart limit**: five tests are `@Disabled` documenting the future requirement. | `HeldTicketSplitMergeQuantityTest`, `RecurringInvoiceServiceQuantityTest`, `CartQuantityLimitTest` (5 skipped). Preserved as is. |
| I-9 | **Production-order maths rounds ratios** (`produced / base` to 6 decimals, requirement lines to 2–4 decimals), so large batches accumulate sub-unit drift against the 6-decimal stock rows. | `ProductionService.java:118-125, 198-201, 225`. |
| I-10 | **Draft sales without a resolvable store are accepted** by design; stock is only taken after strict store resolution (documented in Stage 2). | `SaleService.java:2422, 2465, 3853`. Preserve. |

### P3
`QuantityMath` Javadoc says "not yet used by any service" although `SaleService` uses it; for a sub-resolution stock-in the service would also write a movement row whose stored quantity rounds to zero (inferred from the column type; not separately asserted).

## 3. Demonstrated by tests (red now, green after Stage 5)
`InventoryQuantityScaleIntegrationTest` (new, 7 tests): 4 fail today because the request is accepted — stock-in 7 decimals, adjust 7 decimals, transfer 1.005, PO line 0.005 — and 3 controls pass.

## 4. Migration dependency matrix

| Migration | Schema change | Entity/service dependents | Prerequisite data | MySQL / locking | Verified here |
|---|---|---|---|---|---|
| V155 | unique key (`snapshot_date`, `store_id`, `product_id`) on `inventory_snapshots` | `InventorySnapshotService` (existsBy fast path), `InventorySnapshot` | **no duplicate (date, store, product) rows**; the migration fails rather than merging | index build on a hot table | applied on an empty schema; concurrency tests (`InventoryCountSafetyConcurrencyIntegrationTest`) pass |
| V156 | adds `counted_at`, `counted_by_id`, `expected_at_count`, `applied_variance`, `posted_by_id` (all `DECIMAL(18,2)` where numeric) and `stock_movements.inventory_snapshot_id` + FK | `InventorySnapshot` (+37 lines), `StockMovement`, `InventoryService` (+270) | none; old rows keep NULL | guarded `ALTER`s | applied; `InventoryHybridCountIntegrationTest` 21 pass |
| V158 | unique (`supplier_id`, `invoice_number`) on `supplier_invoices` | `SupplierInvoice*`, `PurchasingWorkflowService` | **no duplicates per supplier after trimming whitespace/control characters** | index build | **fixture test executed in this task: `SupplierInvoiceNumberMigrationIntegrationTest` 4/4 pass** (duplicates stop the migration without changing data) |
| V159 | CHECK constraint on invoice number (no leading/trailing code points 0–32, not empty) | same + `SupplierInvoiceNumberCheckDefinitionTest` | no existing violating rows | **MySQL ≥ 8.0.16**; `ALGORITHM=COPY, LOCK=SHARED` rebuilds the table and blocks writes; stored-definition comparison written for 8.0.46 (the version used here) | `SupplierInvoiceNumberConstraintIntegrationTest` 5/5 and `…CheckDefinitionTest` pass on 8.0.46 |
| V160 | 13 columns in 6 tables to `DECIMAL(22,3)`/`(22,6)` — see below | `SaleLine` ×4, `DeliveryNoteLine`, `KitchenTicketLine`, `StockItem`, `StockMovement`, `InventorySnapshot` ×5; `QuantityMath`; `SaleService` | tables must be exactly legacy or exactly target; no triggers/views over the six tables | 6 table rebuilds (`COPY`, `SHARED`); `lock_wait_timeout` default is one year; DDL not transactional | applied on an **empty** schema in this task; no data test yet |

**V160 columns:** sale-unit `(22,3)`: `sale_lines.quantity/refunded_quantity/delivered_quantity/stock_deducted_quantity`, `delivery_note_lines.quantity`, `kitchen_ticket_lines.quantity`. Stock-unit `(22,6)`: `stock_items.quantity`, `stock_movements.quantity`, `inventory_snapshots.quantity/counted_quantity/variance_quantity/expected_at_count/applied_variance`. NOT widened and therefore still `(18,2)`: `stock_transfer_lines`, `purchase_lines`, `purchase_order_lines`, `goods_receipt_lines`, `purchase_return_lines`, `supplier_invoice_lines`, production tables, `product_bundle_components`, `purchase_rfq_lines`, `product.cost`.

**Does the project's test environment support V160's techniques?** The repository's configured test database is MySQL 8.0 (the compose tag floats; here 8.0.46). The migration's prepared statements, temporary tables and `ALGORITHM=COPY, LOCK=SHARED` clauses all executed without error on an empty schema (Flyway history shows V160 `success=1`). **Not yet shown:** the duplicate-key abort mechanism's message surviving Flyway, behavior in non-strict `sql_mode`, resume after partial widening, refusal of mixed/other definitions, value preservation, index/foreign-key preservation, and runtime on large tables. Never applied to an existing database.

## 5. Quantity column width matrix (current working tree)

| Width | Columns |
|---|---|
| `DECIMAL(22,6)` stock-unit | `stock_items.quantity`, `stock_movements.quantity`, `inventory_snapshots` ×5 |
| `DECIMAL(22,3)` sale-unit | `sale_lines` ×4, `delivery_note_lines`, `kitchen_ticket_lines` |
| `DECIMAL(18,2)` documents | `stock_transfer_lines`, `purchase_lines`, `purchase_order_lines` ×2, `goods_receipt_lines`, `purchase_return_lines`, `supplier_invoice_lines`, `production_*`, `product_bundle_components`, `purchase_rfq_lines`, `supplier_catalog_items` |
| `DECIMAL(15,3)` | `daily_purchases.quantity` |
| cost | `products.cost` `(18,2)`, `sale_lines.cost_price_at_sale` `(18,4)` |

## 6. Existing behavior that must be preserved
- Lock order (product → stock rows, lower store id first) and the `findByIdForUpdate` re-check pattern.
- `stock_applied` / `stock_deducted_quantity` idempotency; refunds restore to the store the sale deducted from, never the refunder's store.
- Store resolution never falls back to "the first store"; a draft may be created without one but cannot take stock.
- Negative stock is refused for every role in adjustments; count posting adds the frozen variance (hybrid model).
- Sale cost snapshot is frozen at deduction time and never recomputed; historical receipts do not change when settings change.
- Credit/receivables authority is unchanged (nothing in inventory touches it).
- The fractional-quantity application switch stays off.

## 7. Test coverage and gaps
- Strong: sale deduction/refund/delivery, concurrency (12 classes), store authorization, hybrid counts, transfers, production, supplier-invoice numbers (V158/V159 now actually executed), `QuantityMath` (33 tests).
- Missing before this stage: any test that a non-sale path rejects over-scale quantities (added, red); a V160-with-data test; multi-store cost-averaging test (blocked on decision I-3); GRN decimal consistency; Flutter validation.

## 8. Recommended implementation order (Stage 5)
1. **I-1:** add one shared exact-or-reject helper for document quantities (≤2 decimals, fits `(18,2)`), and use `QuantityMath.requireExactStockQuantity` (≤6 decimals) for stock-in/adjust/count entries; apply to stock-in, adjust, count, transfer create, purchase create, PO/RFQ/GRN/return/bill lines. Turn the red tests green; add per-path regression tests.
2. **I-4:** add a V160 fixture test (legacy data in, widened values out; resume; refusal paths; strict and non-strict `sql_mode`; foreign keys and indexes preserved) on a scratch database in the disposable container only.
3. Document decisions I-3, I-6 and I-2's release coupling; no change to costing or to the fractional switch.

## 9. Exit criteria for Stage 5
- `InventoryQuantityScaleIntegrationTest` 7/7 green plus tests for the other paths.
- Full backend suite green except documented pre-existing items; no new failures against the Stage 3 baseline (1,449 tests, 0 failures).
- V160 fixture test results recorded with isolation proof.
- Open decisions listed (cost basis, document-column widening, Flutter display/validation).
