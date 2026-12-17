# Commit plan: branch `release/inventory-v162`, 5 commits + 1 optional (proposal; nothing was staged or committed, and no git command was run to make it)

Prepared 2026-10-17 (Stage 10) for the owner, who runs every git command. **Not a statement that the tree is ready to release.** It replaces the 16-commit plan of Stage 9 (kept only in the assistant's scratchpad).

## 0. How this list was made, and what to check first

The file lists come from the Stage 9 state reader (`.git/index` compared with hashes of the working tree, a read-only re-implementation of `git status`), regrouped: the old commits 01+02 became commit 1, 03 to 11 became commit 2, 12 became 3, 13 became 4, 14+15 became 5, 16 became 6. Stage 10 added `REHEARSAL_RUNBOOK.md` and `LOCAL_STAGE10_REPORT.md` and edited existing files; the lists were updated for that. **Not verified:** that each commit builds alone (needs git and a build per commit), and the simplified `.gitignore` reader. Run the check in 0.1 first.

### 0.1 Check that this plan matches git (read-only; run before anything else)

```
git status --porcelain -uall | cut -c4- | sort > /tmp/now.txt
wc -l /tmp/now.txt
cat MenaLeabTest/release-prep/commit-plan/*.txt | sort > /tmp/planned.txt
comm -23 /tmp/now.txt /tmp/planned.txt   # files git sees that the plan does not list: must print nothing
comm -13 /tmp/now.txt /tmp/planned.txt   # files the plan lists that git does not see: must print nothing
```

Every path git reports must be in `commit-01.txt` to `commit-06.txt` or in `do-not-commit.txt`. If either `comm` prints anything, stop and tell the assistant.

## 1. Principles

- Commits 3 and 4 (Flutter) need nothing from each other; both only need the backend contract of commit 2. Commit 5 needs nothing from the others to build.
- `git add --pathspec-from-file` stages exactly the listed paths and, for a modified file, the whole file. No file in this plan needs `git add -p`.
- Tag **one reviewed commit** only after the full suites ran on a clean checkout of it. The release is NOT ready: see `OPEN_ITEMS_FOR_HUMAN.md`.
- Commit messages end with the assistant attribution line the project uses; drop it if you prefer.

## 2. The commits

| # | Commit | Files |
|---|---|---|
| 1 | `test: disposable-database guard, shared fixtures and race helpers, JWT and mail test hygiene; ignore env and test output` | 29 |
| 2 | `feat(backend): shifts/Z report, daily report, inventory counts, store membership, purchasing, fractional quantities, costing, out-of-band migration (V152-V163)` | 222 |
| 3 | `feat(pos): quantity rules, Z/daily reports and printing, store handling, Item Management paging and Adjust cost` | 108 |
| 4 | `feat(mobile): quantity rules, store membership gate, Item Management paging and Adjust cost` | 84 |
| 5 | `ci(release): manual approved deploy (pre-flight, stop, verified backup, migrate), release-prep docs, rehearsal runbook` | 42 |
| 6 | `docs(reports): local release and inventory stage reports 1 to 10` | 16 |

New branch first (the uncommitted work comes with you):

```
git switch -c release/inventory-v162
```

## 3. Commands

### Before commit 1: untrack the junk files (index only; nothing is deleted from disk)

```
git rm --cached -- .DS_Store
git rm --cached -- MenaLeabTest/backend-spring-boot/.classpath
git rm --cached -- MenaLeabTest/backend-spring-boot/.project
git rm --cached -- MenaLeabTest/backend-spring-boot/.settings/org.eclipse.core.resources.prefs
git rm --cached -- MenaLeabTest/backend-spring-boot/.settings/org.eclipse.jdt.apt.core.prefs
git rm --cached -- MenaLeabTest/backend-spring-boot/.settings/org.eclipse.jdt.core.prefs
git rm --cached -- MenaLeabTest/backend-spring-boot/.settings/org.eclipse.m2e.core.prefs
git rm --cached -- MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/controller/EstimateController.java.bak
git rm --cached -- test-results/.last-run.json
```

Then apply the `.gitignore` additions of section 6 if you have not already (commit 1 stages `.gitignore`). `.vscode/settings.json` and `.classpath`: leave them out of every commit (section 6).

### Commit 1

Test infrastructure first, so every later commit can be tested: the global test-endpoint guard (TEST_DB_* env vars), shared fixtures, race helpers, surefire settings, JWT secret validation tests, plus `.gitignore` and `.claude/settings.json` (git add/commit/reset/rm allow rules removed; deny rules for push, reset --hard, clean, checkout --, stash, rebase, pull, fetch added). The tracked-junk files are untracked here (`git rm --cached`, section 3).

```
git add --pathspec-from-file=MenaLeabTest/release-prep/commit-plan/commit-01.txt
# the staged deletions from "git rm --cached" above are committed here too
git commit -m "test: disposable-database guard, shared fixtures and race helpers, JWT and mail test hygiene; ignore env and test output" -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"
```

**29 file(s):**

```
.claude/settings.json
.gitignore
MenaLeabTest/backend-spring-boot/pom.xml
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/security/JwtUtil.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/service/AuthService.java
MenaLeabTest/backend-spring-boot/src/main/resources/application.yml
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/ApplicationIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/AuthResetRequestRoutesTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/DisposableTestContextGuard.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/DisposableTestContextGuardTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/DisposableTestEndpoint.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/DisposableTestEndpointTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/EstimateWorkflowIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/FailOnNthMovementInsertConfig.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/PauseOnInvoiceUpdateConfig.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/PauseOnOrderWriteConfig.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/PauseOnStockLockConfig.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/Phase1Fixtures.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/Phase1Ops.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/SaleLifecycleProtectionIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/SettingsControllerIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/TestGuardInventory.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/TestGuardInventoryTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/TestMailIsolationIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/security/JwtSecretExampleFilesTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/security/JwtUtilSecretValidationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/service/AuthServiceResetRequestTest.java
MenaLeabTest/backend-spring-boot/src/test/resources/META-INF/spring.factories
MenaLeabTest/backend-spring-boot/src/test/resources/application-test.properties
```

### Commit 2

The whole backend and its migrations V152-V163. These themes are coupled by the schema, so they are ONE commit (the earlier 16-commit plan listed nine backend themes; whether each built alone was never tested). Includes the out-of-band migration tool (MigrateMain, FlywayStartupStrategy, bundled preflight SQL). The single-store fallback (missing `storeId` uses the caller's only store, else 400) for stock adjust/in, the inventory reads, counts, snapshots, transfers, purchases and production, in one place (`StoreAccessService`); the `X-App-Version` request log filter; creating and editing stores for the OWNER/ADMIN role (`StoreController`) and the `STORE_MANAGE` permission seed (V163); the owner/own-stores scope of `GET /api/reports/inventory-valuation` (`StoreAccessService#resolveReadScope`); preflight check P14 (bundled copy included). No Angular change is needed (section 5).

```
git add --pathspec-from-file=MenaLeabTest/release-prep/commit-plan/commit-02.txt
git commit -m "feat(backend): shifts/Z report, daily report, inventory counts, store membership, purchasing, fractional quantities, costing, out-of-band migration (V152-V163)" -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"
```

After commit 2, check it builds: `cd MenaLeabTest/backend-spring-boot && mvn -o -B test-compile` (and `cd ../..` afterwards).

**222 file(s):**

```
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/config/AppVersionLogFilter.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/config/FlywayStartupStrategy.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/controller/InventoryController.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/controller/InventorySnapshotController.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/controller/ProductController.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/controller/ProductionController.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/controller/ReportController.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/controller/StoreController.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/controller/SupplierInvoiceController.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/controller/UserController.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/controller/ZReportController.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/domain/CartItem.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/domain/DeliveryNoteLine.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/domain/GoodsReceiptLine.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/domain/InventorySnapshot.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/domain/KitchenTicketLine.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/domain/Product.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/domain/ProductBundleComponent.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/domain/ProductionOrder.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/domain/ProductionOrderLine.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/domain/ProductionRecipe.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/domain/ProductionRecipeLine.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/domain/Purchase.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/domain/PurchaseLine.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/domain/PurchaseOrderLine.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/domain/PurchaseReturnLine.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/domain/PurchaseRfqLine.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/domain/Sale.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/domain/SaleCreditReturn.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/domain/SaleLine.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/domain/Shift.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/domain/ShiftZReport.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/domain/StockItem.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/domain/StockMovement.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/domain/StockTransferLine.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/domain/SupplierInvoice.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/domain/SupplierInvoiceLine.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/domain/Unit.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/domain/UserStore.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/dto/InventoryDtos.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/dto/ProductDtos.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/dto/ProductionDtos.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/dto/PurchaseDtos.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/dto/PurchasingWorkflowDtos.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/dto/ReportDtos.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/dto/StoreDtos.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/dto/TransferDtos.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/dto/UnitDtos.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/dto/UserStoreDtos.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/dto/ZReportDtos.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/exception/CartValidationException.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/exception/GlobalExceptionHandler.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/repository/CashEventRepository.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/repository/DeliveryNoteRepository.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/repository/InventorySnapshotRepository.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/repository/PaymentRepository.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/repository/ProductRepository.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/repository/ProductionOrderRepository.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/repository/PurchaseOrderLineRepository.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/repository/PurchaseOrderRepository.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/repository/PurchaseRepository.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/repository/SaleCreditReturnRepository.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/repository/SaleRepository.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/repository/ShiftRepository.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/repository/ShiftZReportRepository.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/repository/StockItemRepository.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/repository/StockTransferRepository.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/repository/SupplierInvoiceRepository.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/repository/UserStoreRepository.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/security/StoreAccessService.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/service/CartService.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/service/CreditCollectionService.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/service/DailyFinancialReportService.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/service/DeliveryNoteService.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/service/HeldTicketService.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/service/InventoryService.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/service/InventorySnapshotService.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/service/InventoryStoreResolver.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/service/PaymentService.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/service/ProductConversionService.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/service/ProductService.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/service/ProductUnitRules.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/service/ProductionService.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/service/PurchaseService.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/service/PurchasingWorkflowService.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/service/QuantityMath.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/service/RecurringInvoiceService.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/service/RegisterService.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/service/ReportService.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/service/SaleService.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/service/ShiftCashService.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/service/ShiftResolver.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/service/ShiftService.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/service/StockTransferService.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/service/StoreService.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/service/UnitService.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/service/UserStoreService.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/service/WeightedAverageCost.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/service/XReportService.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/service/ZReportService.java
MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/tools/MigrateMain.java
MenaLeabTest/backend-spring-boot/src/main/resources/db/migration/V152__shift_z_reports.sql
MenaLeabTest/backend-spring-boot/src/main/resources/db/migration/V153__shift_pending_z_figures.sql
MenaLeabTest/backend-spring-boot/src/main/resources/db/migration/V154__sale_completed_at_and_credit_return_events.sql
MenaLeabTest/backend-spring-boot/src/main/resources/db/migration/V155__inventory_snapshots_unique_date_store_product.sql
MenaLeabTest/backend-spring-boot/src/main/resources/db/migration/V156__inventory_hybrid_count.sql
MenaLeabTest/backend-spring-boot/src/main/resources/db/migration/V157__user_stores.sql
MenaLeabTest/backend-spring-boot/src/main/resources/db/migration/V158__supplier_invoice_number_unique_per_supplier.sql
MenaLeabTest/backend-spring-boot/src/main/resources/db/migration/V159__supplier_invoice_number_canonical_check.sql
MenaLeabTest/backend-spring-boot/src/main/resources/db/migration/V160__widen_fractional_quantity_columns.sql
MenaLeabTest/backend-spring-boot/src/main/resources/db/migration/V161__widen_document_quantity_columns.sql
MenaLeabTest/backend-spring-boot/src/main/resources/db/migration/V162__units_allows_fraction.sql
MenaLeabTest/backend-spring-boot/src/main/resources/db/migration/V163__add_store_manage_permission.sql
MenaLeabTest/backend-spring-boot/src/main/resources/preflight/preflight_readonly.sql
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/LockSequence.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/config/AppVersionLogFilterTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/config/FlywayStartupStrategyTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/CartLimitHttpIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/CartPaymentShiftIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/CartRefundLedgerIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/ConfirmInvoiceAfterRefundIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/ConversionAndPurchaseConcurrencyIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/CustomerCreditCollectionIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/CustomerCreditFinancialIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/DailyReportIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/DeliveryNoteControllerIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/DeviceRegisterBindingIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/DocumentQuantityWidenMigrationIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/GoodsReceiptConcurrencyIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/GoodsReceiptFixtures.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/GoodsReceiptRollbackIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/GoodsReceiptSafetyIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/InventoryAdjustStoreFallbackIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/InventoryControllerIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/InventoryCountSafetyConcurrencyIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/InventoryCountSafetyIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/InventoryEntryPointScaleIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/InventoryFractionalUnitPrecisionIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/InventoryHybridCountIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/InventoryLockOrderDeadlockIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/InventoryP1ConcurrencyIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/InventoryP1SafetyIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/InventoryQuantityScaleIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/InventoryStoreAuthorizationIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/InventoryValuationReportScopeIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/LegacyPurchaseReceiveStoreIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/MigrateMainIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/PaymentImmutabilityIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/PreflightReadonlySqlIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/ProductCatalogIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/ProductConversionStoreIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/ProductCostProtectionIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/ProductionCompletionRollbackIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/ProductionConcurrencyIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/ProductionStartCancelReverseRaceIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/ProductionStoreAuthorizationIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/PurchasingWorkflowIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/QuantityColumnWidenMigrationIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/RefundInventoryConcurrencyIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/RefundInventoryRestorationIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/RegisterShiftIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/ReportControllerIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/SaleStockLockOrderIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/SalesReportSaleTimeCostIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/SeededUsersStoreAccess.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/ShiftCashEventIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/ShiftConcurrencyIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/ShiftForceCloseConcurrencyIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/ShiftForceCloseIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/ShiftLifecycleIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/ShiftOpenStoreAuthorizationIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/ShiftPaymentAttributionConcurrencyIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/ShiftPaymentAttributionIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/StockTransferAuthorizationIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/StockTransferConcurrencyIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/StoreDestinationsIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/StoreFallbackAllEndpointsIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/StoreManageAuthorizationIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/StoreManagePermissionSeedIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/StoreTerminals.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/SupplierBillFixtures.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/SupplierBillReceivingConcurrencyIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/SupplierBillReceivingIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/SupplierBillReceivingRollbackIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/SupplierBillStoreAuthorizationIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/SupplierInvoiceNumberConstraintIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/SupplierInvoiceNumberEditRaceIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/SupplierInvoiceNumberMigrationEndpointGuardTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/SupplierInvoiceNumberMigrationIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/SupplierInvoiceNumberTranslationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/SupplierInvoiceValidationIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/UnitFractionLegacyRowsIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/UnitFractionRuleIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/UnitsAllowsFractionMigrationIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/UserStoreMembershipIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/WaiterQrOrderStockCheckIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/WeightedAverageCostIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/XReportIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/ZReportConcurrencyIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/ZReportIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/controller/ZReportPendingSnapshotIntegrationTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/service/CartQuantityLimitTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/service/CartServiceTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/service/CreditCollectionServiceTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/service/DeliveryNoteServiceGuardTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/service/HeldTicketHistoryGuardTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/service/HeldTicketServiceTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/service/HeldTicketSplitMergeQuantityTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/service/PaymentServiceTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/service/ProductionServiceCompleteOrderTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/service/QuantityMathTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/service/RecurringInvoiceServiceQuantityTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/service/SaleServiceAcceptanceTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/service/SaleServiceCreditTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/service/SaleServiceGuardTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/service/SaleServiceQuantityTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/service/StockWriterLockOrderTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/service/SupplierInvoiceNumberCheckDefinitionTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/service/SupplierInvoiceNumberConflictMatcherTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/service/SupplierInvoiceNumberFormatMatcherTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/service/WeightedAverageCostTest.java
MenaLeabTest/backend-spring-boot/src/test/java/com/kaknnea/pos/tools/PreflightResourceTest.java
```

### Commit 3

POS Flutter app: sources, l10n (including the generated files, which are tracked) and tests. Version 1.1.0+2 (`pubspec.yaml`, `app_version.dart`) and the `X-App-*` headers on every call. Settings -> Stores & Registers screen (create/edit stores and registers; `stores_registers_screen.dart`, `store_admin_service.dart`); the sidebar footer shows the device's real store, register and the app version (`PosDrawerFooter`); Force Close Shift on Shift History for managers/owners.

```
git add --pathspec-from-file=MenaLeabTest/release-prep/commit-plan/commit-03.txt
git commit -m "feat(pos): quantity rules, Z/daily reports and printing, store handling, Item Management paging and Adjust cost" -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"
```

**108 file(s):**

```
MenaLeabTest/frontend-flutter-pos/lib/core/config/app_config.dart
MenaLeabTest/frontend-flutter-pos/lib/core/config/app_version.dart
MenaLeabTest/frontend-flutter-pos/lib/core/models/daily_report_model.dart
MenaLeabTest/frontend-flutter-pos/lib/core/models/z_report_model.dart
MenaLeabTest/frontend-flutter-pos/lib/core/services/api_service.dart
MenaLeabTest/frontend-flutter-pos/lib/core/services/store_admin_service.dart
MenaLeabTest/frontend-flutter-pos/lib/core/utils/quantity_format.dart
MenaLeabTest/frontend-flutter-pos/lib/core/utils/quantity_input.dart
MenaLeabTest/frontend-flutter-pos/lib/core/utils/register_access.dart
MenaLeabTest/frontend-flutter-pos/lib/features/inventory/models/inventory_models.dart
MenaLeabTest/frontend-flutter-pos/lib/features/inventory/providers/inventory_provider.dart
MenaLeabTest/frontend-flutter-pos/lib/features/inventory/providers/inventory_store_provider.dart
MenaLeabTest/frontend-flutter-pos/lib/features/inventory/screens/create_purchase_order.dart
MenaLeabTest/frontend-flutter-pos/lib/features/inventory/screens/create_recipe.dart
MenaLeabTest/frontend-flutter-pos/lib/features/inventory/screens/create_transfer_order.dart
MenaLeabTest/frontend-flutter-pos/lib/features/inventory/screens/daily_purchase_dialog.dart
MenaLeabTest/frontend-flutter-pos/lib/features/inventory/screens/daily_purchases_screen.dart
MenaLeabTest/frontend-flutter-pos/lib/features/inventory/screens/inventory_counts_screen.dart
MenaLeabTest/frontend-flutter-pos/lib/features/inventory/screens/inventory_history_screen.dart
MenaLeabTest/frontend-flutter-pos/lib/features/inventory/screens/inventory_summary_screen.dart
MenaLeabTest/frontend-flutter-pos/lib/features/inventory/screens/inventory_valuation_screen.dart
MenaLeabTest/frontend-flutter-pos/lib/features/inventory/screens/productions_screen.dart
MenaLeabTest/frontend-flutter-pos/lib/features/inventory/screens/purchase_orders_screen.dart
MenaLeabTest/frontend-flutter-pos/lib/features/inventory/screens/receive_goods_dialog.dart
MenaLeabTest/frontend-flutter-pos/lib/features/inventory/screens/stock_adjustments_screen.dart
MenaLeabTest/frontend-flutter-pos/lib/features/inventory/screens/transfer_orders_screen.dart
MenaLeabTest/frontend-flutter-pos/lib/features/inventory/services/inventory_report_pdfs.dart
MenaLeabTest/frontend-flutter-pos/lib/features/inventory/services/inventory_service.dart
MenaLeabTest/frontend-flutter-pos/lib/features/inventory/utils/inventory_count_format.dart
MenaLeabTest/frontend-flutter-pos/lib/features/inventory/widgets/inventory_store_gate.dart
MenaLeabTest/frontend-flutter-pos/lib/features/pos/models/product_models.dart
MenaLeabTest/frontend-flutter-pos/lib/features/pos/models/unit_models.dart
MenaLeabTest/frontend-flutter-pos/lib/features/pos/providers/product_provider.dart
MenaLeabTest/frontend-flutter-pos/lib/features/pos/providers/z_report_provider.dart
MenaLeabTest/frontend-flutter-pos/lib/features/pos/screens/_pos_drawer.dart
MenaLeabTest/frontend-flutter-pos/lib/features/pos/screens/item_management_screen.dart
MenaLeabTest/frontend-flutter-pos/lib/features/pos/screens/payment_screen.dart
MenaLeabTest/frontend-flutter-pos/lib/features/pos/screens/settings_modules_screen.dart
MenaLeabTest/frontend-flutter-pos/lib/features/pos/screens/shift_history_screen.dart
MenaLeabTest/frontend-flutter-pos/lib/features/pos/screens/stores_registers_screen.dart
MenaLeabTest/frontend-flutter-pos/lib/features/pos/screens/unit_management_screen.dart
MenaLeabTest/frontend-flutter-pos/lib/features/pos/screens/z_report_screen.dart
MenaLeabTest/frontend-flutter-pos/lib/features/pos/screens/z_report_select_screen.dart
MenaLeabTest/frontend-flutter-pos/lib/features/pos/services/print_service.dart
MenaLeabTest/frontend-flutter-pos/lib/features/pos/services/printing/daily_report_a4_renderer.dart
MenaLeabTest/frontend-flutter-pos/lib/features/pos/services/printing/daily_report_print_document.dart
MenaLeabTest/frontend-flutter-pos/lib/features/pos/services/printing/daily_report_thermal_renderer.dart
MenaLeabTest/frontend-flutter-pos/lib/features/pos/services/printing/escpos_receipt_builder.dart
MenaLeabTest/frontend-flutter-pos/lib/features/pos/services/printing/x_report_print_document.dart
MenaLeabTest/frontend-flutter-pos/lib/features/pos/services/printing/z_report_a4_renderer.dart
MenaLeabTest/frontend-flutter-pos/lib/features/pos/services/printing/z_report_print_document.dart
MenaLeabTest/frontend-flutter-pos/lib/features/pos/services/printing/z_report_thermal_renderer.dart
MenaLeabTest/frontend-flutter-pos/lib/features/pos/services/product_service.dart
MenaLeabTest/frontend-flutter-pos/lib/features/pos/services/shift_service.dart
MenaLeabTest/frontend-flutter-pos/lib/features/pos/widgets/receipt_paper_view.dart
MenaLeabTest/frontend-flutter-pos/lib/features/pos/widgets/receipt_preview_screen.dart
MenaLeabTest/frontend-flutter-pos/lib/features/reports/providers/daily_report_provider.dart
MenaLeabTest/frontend-flutter-pos/lib/features/reports/screens/category_performance_screen.dart
MenaLeabTest/frontend-flutter-pos/lib/features/reports/screens/cogs_report_screen.dart
MenaLeabTest/frontend-flutter-pos/lib/features/reports/screens/daily_report_screen.dart
MenaLeabTest/frontend-flutter-pos/lib/features/reports/screens/reports_hub_screen.dart
MenaLeabTest/frontend-flutter-pos/lib/features/reports/screens/sales_by_item_screen.dart
MenaLeabTest/frontend-flutter-pos/lib/features/reports/screens/sales_by_modifier_screen.dart
MenaLeabTest/frontend-flutter-pos/lib/features/reports/screens/sales_report_screen.dart
MenaLeabTest/frontend-flutter-pos/lib/features/reports/screens/sales_summary_report_screen.dart
MenaLeabTest/frontend-flutter-pos/lib/features/reports/screens/stock_movement_screen.dart
MenaLeabTest/frontend-flutter-pos/lib/features/reports/screens/top_products_screen.dart
MenaLeabTest/frontend-flutter-pos/lib/features/reports/services/daily_report_csv.dart
MenaLeabTest/frontend-flutter-pos/lib/features/reports/services/daily_report_export_service.dart
MenaLeabTest/frontend-flutter-pos/lib/features/reports/services/report_file_saver.dart
MenaLeabTest/frontend-flutter-pos/lib/l10n/app_en.arb
MenaLeabTest/frontend-flutter-pos/lib/l10n/app_km.arb
MenaLeabTest/frontend-flutter-pos/lib/l10n/generated/app_localizations.dart
MenaLeabTest/frontend-flutter-pos/lib/l10n/generated/app_localizations_en.dart
MenaLeabTest/frontend-flutter-pos/lib/l10n/generated/app_localizations_km.dart
MenaLeabTest/frontend-flutter-pos/lib/main.dart
MenaLeabTest/frontend-flutter-pos/pubspec.yaml
MenaLeabTest/frontend-flutter-pos/test/app_version_header_test.dart
MenaLeabTest/frontend-flutter-pos/test/cart_item_integer_qty_parsing_test.dart
MenaLeabTest/frontend-flutter-pos/test/daily_report_export_test.dart
MenaLeabTest/frontend-flutter-pos/test/daily_report_fixture.dart
MenaLeabTest/frontend-flutter-pos/test/daily_report_print_test.dart
MenaLeabTest/frontend-flutter-pos/test/daily_report_stub.dart
MenaLeabTest/frontend-flutter-pos/test/daily_report_test.dart
MenaLeabTest/frontend-flutter-pos/test/drawer_footer_test.dart
MenaLeabTest/frontend-flutter-pos/test/inventory_count_state_test.dart
MenaLeabTest/frontend-flutter-pos/test/inventory_stock_flow_test.dart
MenaLeabTest/frontend-flutter-pos/test/inventory_store_context_test.dart
MenaLeabTest/frontend-flutter-pos/test/inventory_store_support.dart
MenaLeabTest/frontend-flutter-pos/test/item_management_screen_test.dart
MenaLeabTest/frontend-flutter-pos/test/product_notifier_failure_test.dart
MenaLeabTest/frontend-flutter-pos/test/purchase_order_open_quantity_test.dart
MenaLeabTest/frontend-flutter-pos/test/quantity_format_test.dart
MenaLeabTest/frontend-flutter-pos/test/quantity_input_adjustments_test.dart
MenaLeabTest/frontend-flutter-pos/test/quantity_input_counts_test.dart
MenaLeabTest/frontend-flutter-pos/test/quantity_input_forms_test.dart
MenaLeabTest/frontend-flutter-pos/test/quantity_input_purchase_order_test.dart
MenaLeabTest/frontend-flutter-pos/test/quantity_input_test.dart
MenaLeabTest/frontend-flutter-pos/test/quantity_l10n_test.dart
MenaLeabTest/frontend-flutter-pos/test/receipt_quantity_text_test.dart
MenaLeabTest/frontend-flutter-pos/test/shift_history_force_close_test.dart
MenaLeabTest/frontend-flutter-pos/test/stores_registers_screen_test.dart
MenaLeabTest/frontend-flutter-pos/test/transfer_source_store_test.dart
MenaLeabTest/frontend-flutter-pos/test/unit_allows_fraction_test.dart
MenaLeabTest/frontend-flutter-pos/test/x_report_test.dart
MenaLeabTest/frontend-flutter-pos/test/z_report_fixture.dart
MenaLeabTest/frontend-flutter-pos/test/z_report_print_test.dart
MenaLeabTest/frontend-flutter-pos/test/z_report_test.dart
```

### Commit 4

Mobile Flutter app: sources, l10n (including the generated files) and tests. Version 1.1.0+2 and the `X-App-*` headers on every call.

```
git add --pathspec-from-file=MenaLeabTest/release-prep/commit-plan/commit-04.txt
git commit -m "feat(mobile): quantity rules, store membership gate, Item Management paging and Adjust cost" -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"
```

**84 file(s):**

```
MenaLeabTest/frontend_flutter_mobile_app/lib/core/config/app_config.dart
MenaLeabTest/frontend_flutter_mobile_app/lib/core/config/app_version.dart
MenaLeabTest/frontend_flutter_mobile_app/lib/core/models/permitted_store.dart
MenaLeabTest/frontend_flutter_mobile_app/lib/core/providers/store_context_provider.dart
MenaLeabTest/frontend_flutter_mobile_app/lib/core/services/api_service.dart
MenaLeabTest/frontend_flutter_mobile_app/lib/core/services/store_context_service.dart
MenaLeabTest/frontend_flutter_mobile_app/lib/core/utils/quantity_format.dart
MenaLeabTest/frontend_flutter_mobile_app/lib/core/utils/quantity_input.dart
MenaLeabTest/frontend_flutter_mobile_app/lib/core/widgets/store_gate.dart
MenaLeabTest/frontend_flutter_mobile_app/lib/features/inventory/models/inventory_models.dart
MenaLeabTest/frontend_flutter_mobile_app/lib/features/inventory/models/transfer_destination.dart
MenaLeabTest/frontend_flutter_mobile_app/lib/features/inventory/providers/inventory_provider.dart
MenaLeabTest/frontend_flutter_mobile_app/lib/features/inventory/providers/production_provider.dart
MenaLeabTest/frontend_flutter_mobile_app/lib/features/inventory/screens/create_purchase_order.dart
MenaLeabTest/frontend_flutter_mobile_app/lib/features/inventory/screens/create_recipe.dart
MenaLeabTest/frontend_flutter_mobile_app/lib/features/inventory/screens/create_transfer_order.dart
MenaLeabTest/frontend_flutter_mobile_app/lib/features/inventory/screens/daily_purchase_dialog.dart
MenaLeabTest/frontend_flutter_mobile_app/lib/features/inventory/screens/daily_purchases_screen.dart
MenaLeabTest/frontend_flutter_mobile_app/lib/features/inventory/screens/inventory_counts_screen.dart
MenaLeabTest/frontend_flutter_mobile_app/lib/features/inventory/screens/inventory_history_screen.dart
MenaLeabTest/frontend_flutter_mobile_app/lib/features/inventory/screens/inventory_summary_screen.dart
MenaLeabTest/frontend_flutter_mobile_app/lib/features/inventory/screens/inventory_valuation_screen.dart
MenaLeabTest/frontend_flutter_mobile_app/lib/features/inventory/screens/productions_screen.dart
MenaLeabTest/frontend_flutter_mobile_app/lib/features/inventory/screens/purchase_orders_screen.dart
MenaLeabTest/frontend_flutter_mobile_app/lib/features/inventory/screens/receive_goods_dialog.dart
MenaLeabTest/frontend_flutter_mobile_app/lib/features/inventory/screens/stock_adjustments_screen.dart
MenaLeabTest/frontend_flutter_mobile_app/lib/features/inventory/screens/transfer_orders_screen.dart
MenaLeabTest/frontend_flutter_mobile_app/lib/features/inventory/services/inventory_report_pdfs.dart
MenaLeabTest/frontend_flutter_mobile_app/lib/features/inventory/services/inventory_service.dart
MenaLeabTest/frontend_flutter_mobile_app/lib/features/inventory/utils/inventory_count_format.dart
MenaLeabTest/frontend_flutter_mobile_app/lib/features/pos/models/product_models.dart
MenaLeabTest/frontend_flutter_mobile_app/lib/features/pos/models/unit_models.dart
MenaLeabTest/frontend_flutter_mobile_app/lib/features/pos/providers/product_provider.dart
MenaLeabTest/frontend_flutter_mobile_app/lib/features/pos/providers/shift_provider.dart
MenaLeabTest/frontend_flutter_mobile_app/lib/features/pos/screens/bill_detail_page.dart
MenaLeabTest/frontend_flutter_mobile_app/lib/features/pos/screens/item_management_screen.dart
MenaLeabTest/frontend_flutter_mobile_app/lib/features/pos/screens/shift_screen.dart
MenaLeabTest/frontend_flutter_mobile_app/lib/features/pos/screens/unit_management_screen.dart
MenaLeabTest/frontend_flutter_mobile_app/lib/features/pos/services/print_service.dart
MenaLeabTest/frontend_flutter_mobile_app/lib/features/pos/services/printing/escpos_receipt_builder.dart
MenaLeabTest/frontend_flutter_mobile_app/lib/features/pos/services/product_service.dart
MenaLeabTest/frontend_flutter_mobile_app/lib/features/pos/services/shift_service.dart
MenaLeabTest/frontend_flutter_mobile_app/lib/features/pos/widgets/receipt_paper_view.dart
MenaLeabTest/frontend_flutter_mobile_app/lib/features/reports/screens/category_performance_screen.dart
MenaLeabTest/frontend_flutter_mobile_app/lib/features/reports/screens/cogs_report_screen.dart
MenaLeabTest/frontend_flutter_mobile_app/lib/features/reports/screens/reports_hub_screen.dart
MenaLeabTest/frontend_flutter_mobile_app/lib/features/reports/screens/sales_by_item_screen.dart
MenaLeabTest/frontend_flutter_mobile_app/lib/features/reports/screens/sales_by_modifier_screen.dart
MenaLeabTest/frontend_flutter_mobile_app/lib/features/reports/screens/sales_report_screen.dart
MenaLeabTest/frontend_flutter_mobile_app/lib/features/reports/screens/sales_summary_report_screen.dart
MenaLeabTest/frontend_flutter_mobile_app/lib/features/reports/screens/stock_movement_screen.dart
MenaLeabTest/frontend_flutter_mobile_app/lib/features/reports/screens/top_products_screen.dart
MenaLeabTest/frontend_flutter_mobile_app/lib/l10n/app_en.arb
MenaLeabTest/frontend_flutter_mobile_app/lib/l10n/app_km.arb
MenaLeabTest/frontend_flutter_mobile_app/lib/l10n/generated/app_localizations.dart
MenaLeabTest/frontend_flutter_mobile_app/lib/l10n/generated/app_localizations_en.dart
MenaLeabTest/frontend_flutter_mobile_app/lib/l10n/generated/app_localizations_km.dart
MenaLeabTest/frontend_flutter_mobile_app/lib/main.dart
MenaLeabTest/frontend_flutter_mobile_app/pubspec.yaml
MenaLeabTest/frontend_flutter_mobile_app/test/app_version_header_test.dart
MenaLeabTest/frontend_flutter_mobile_app/test/inventory_count_state_test.dart
MenaLeabTest/frontend_flutter_mobile_app/test/inventory_layout_test.dart
MenaLeabTest/frontend_flutter_mobile_app/test/inventory_store_requests_test.dart
MenaLeabTest/frontend_flutter_mobile_app/test/item_cost_form_test.dart
MenaLeabTest/frontend_flutter_mobile_app/test/item_management_load_test.dart
MenaLeabTest/frontend_flutter_mobile_app/test/no_store_one_fallback_test.dart
MenaLeabTest/frontend_flutter_mobile_app/test/product_notifier_failure_test.dart
MenaLeabTest/frontend_flutter_mobile_app/test/purchase_order_open_quantity_test.dart
MenaLeabTest/frontend_flutter_mobile_app/test/quantity_format_test.dart
MenaLeabTest/frontend_flutter_mobile_app/test/quantity_input_adjustments_test.dart
MenaLeabTest/frontend_flutter_mobile_app/test/quantity_input_counts_test.dart
MenaLeabTest/frontend_flutter_mobile_app/test/quantity_input_forms_test.dart
MenaLeabTest/frontend_flutter_mobile_app/test/quantity_input_purchase_order_test.dart
MenaLeabTest/frontend_flutter_mobile_app/test/quantity_input_test.dart
MenaLeabTest/frontend_flutter_mobile_app/test/quantity_l10n_test.dart
MenaLeabTest/frontend_flutter_mobile_app/test/receipt_quantity_text_test.dart
MenaLeabTest/frontend_flutter_mobile_app/test/shift_open_store_test.dart
MenaLeabTest/frontend_flutter_mobile_app/test/store_context_test.dart
MenaLeabTest/frontend_flutter_mobile_app/test/store_gate_test.dart
MenaLeabTest/frontend_flutter_mobile_app/test/store_pickers_test.dart
MenaLeabTest/frontend_flutter_mobile_app/test/support/store_context_support.dart
MenaLeabTest/frontend_flutter_mobile_app/test/transfer_destination_picker_test.dart
MenaLeabTest/frontend_flutter_mobile_app/test/transfer_source_actions_test.dart
MenaLeabTest/frontend_flutter_mobile_app/test/unit_allows_fraction_test.dart
```

### Commit 5

Deploy workflow, env examples, compose files, scripts and the release-prep documents, including this plan and its per-commit lists, `STORE_MEMBERSHIP_PLAN.md` and `optional/backfill_single_store_memberships.sql` (a manual script: committed as a file, never run by anything). Documentation only apart from the workflow, which has never been run.

```
git add --pathspec-from-file=MenaLeabTest/release-prep/commit-plan/commit-05.txt
git commit -m "ci(release): manual approved deploy (pre-flight, stop, verified backup, migrate), release-prep docs, rehearsal runbook" -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"
```

**42 file(s):**

```
.env.example
.env.prod.example
.env.qrmenu.example
.env.uat.example
.github/workflows/ci.yml
.github/workflows/deploy-prod.yml
CI-CD.md
DELIVERY_CHECKLIST.md
DEVELOPMENT.md
MAINTENANCE.md
MenaLeabTest/backend-spring-boot/.env.example
MenaLeabTest/backend-spring-boot/docker-compose.yml
MenaLeabTest/backend-spring-boot/run-local.sh
MenaLeabTest/release-prep/API_CHANGES.md
MenaLeabTest/release-prep/COMMIT_PLAN.md
MenaLeabTest/release-prep/KHMER_STRINGS_REVIEW.md
MenaLeabTest/release-prep/OPEN_ITEMS_FOR_HUMAN.md
MenaLeabTest/release-prep/REHEARSAL_RUNBOOK.md
MenaLeabTest/release-prep/RELEASE_PLAN.md
MenaLeabTest/release-prep/ROLLBACK_PLAN.md
MenaLeabTest/release-prep/STORE_MEMBERSHIP_PLAN.md
MenaLeabTest/release-prep/commit-plan/commit-01.txt
MenaLeabTest/release-prep/commit-plan/commit-02.txt
MenaLeabTest/release-prep/commit-plan/commit-03.txt
MenaLeabTest/release-prep/commit-plan/commit-04.txt
MenaLeabTest/release-prep/commit-plan/commit-05.txt
MenaLeabTest/release-prep/commit-plan/commit-06.txt
MenaLeabTest/release-prep/commit-plan/do-not-commit.txt
MenaLeabTest/release-prep/optional/backfill_single_store_memberships.sql
MenaLeabTest/release-prep/preflight_readonly.sql
PRODUCTION_DEPLOYMENT_CHECKLIST.md
README.md
STATUS_FEBRUARY_2026.md
TEST_RESULTS.md
deploy-from-local.sh
docker-compose.prod.yml
docs/INCIDENT_REPORT_2026-06-07.md
scripts/bootstrap-uat-vps.sh
scripts/deploy-kaknnea-pos
scripts/migrate-db.sh
scripts/post-deploy-check.sh
scripts/system-health.sh
```

### Commit 6 (optional)

Optional. Reports only; skip it if you do not want them in history.

```
git add --pathspec-from-file=MenaLeabTest/release-prep/commit-plan/commit-06.txt
git commit -m "docs(reports): local release and inventory stage reports 1 to 10" -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"
```

**16 file(s):**

```
MenaLeabTest/local-release-reports/KAKNNEA_LOCAL_RELEASE_AND_INVENTORY_SUMMARY.md
MenaLeabTest/local-release-reports/LOCAL_INVENTORY_STAGE4_AUDIT_REPORT.md
MenaLeabTest/local-release-reports/LOCAL_INVENTORY_STAGE5_IMPLEMENTATION_REPORT.md
MenaLeabTest/local-release-reports/LOCAL_INVENTORY_STAGE6_REVIEW_REPORT.md
MenaLeabTest/local-release-reports/LOCAL_INVENTORY_STAGE7_REPORT.md
MenaLeabTest/local-release-reports/LOCAL_RELEASE_STAGE1_AUDIT_REPORT.md
MenaLeabTest/local-release-reports/LOCAL_RELEASE_STAGE2_FIX_REPORT.md
MenaLeabTest/local-release-reports/LOCAL_RELEASE_STAGE3_VERIFICATION_REPORT.md
MenaLeabTest/local-release-reports/LOCAL_STAGE10_REPORT.md
MenaLeabTest/local-release-reports/LOCAL_STAGE11_REPORT.md
MenaLeabTest/local-release-reports/LOCAL_STAGE12_REPORT.md
MenaLeabTest/local-release-reports/LOCAL_STAGE13_REPORT.md
MenaLeabTest/local-release-reports/LOCAL_STAGE14_REPORT.md
MenaLeabTest/local-release-reports/LOCAL_STAGE15_REPORT.md
MenaLeabTest/local-release-reports/LOCAL_STAGE8_REPORT.md
MenaLeabTest/local-release-reports/LOCAL_STAGE9_REPORT.md
```

### After the last commit (build and test on the clean tree)

The release plan requires the full suites on a clean checkout of the commit you tag. Disposable MySQL only (see `LOCAL_STAGE9_REPORT.md`; `--max-connections=1500`; drop `kaknnea_pos_test` before a full run):

```
git status --porcelain            # must print only the files of section 6 (left out on purpose)
cd MenaLeabTest/backend-spring-boot && mvn -o -B test        # about 7.5 minutes; run it in the background
cd ../frontend-flutter-pos && flutter test --no-pub          # known baseline: 6 pre-existing failures
cd ../frontend_flutter_mobile_app && flutter test --no-pub
```

## 4. Files that serve more than one theme (all inside commit 2, so no split is needed)

Because the whole backend is one commit, these need no `git add -p`. Listed only so a reviewer knows the diff mixes themes.

| File | Also serves |
|---|---|
| `MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/service/InventoryService.java` | counts, store, precision |
| `MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/service/SaleService.java` | precision, daily, cart |
| `MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/service/ProductService.java` | precision, cost |
| `MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/service/StockTransferService.java` | store, precision |
| `MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/service/PurchasingWorkflowService.java` | purch, cost, precision, store |
| `MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/service/PurchaseService.java` | purch, cost, precision |
| `MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/service/ReportService.java` | cost, daily |
| `MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/controller/InventoryController.java` | counts, store |
| `MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/controller/ProductController.java` | cost (+ store reads) |
| `MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/dto/InventoryDtos.java` | counts, precision |
| `MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/dto/ProductDtos.java` | precision, cost |
| `MenaLeabTest/backend-spring-boot/src/main/resources/application.yml` | JWT hardening (T0) and the app.flyway key (out-of-band commit) |
| `MenaLeabTest/backend-spring-boot/pom.xml` | test infra (surefire api.version); it also holds the development default login in the Flyway plugin block: do not touch that block |

## 5. Angular: not part of this release; leave uncommitted

Decision (Stage 11): **no Angular file is in any commit** and none is edited, run or tested by this work. Angular is out of scope; the admin image is built from `admin-panel-angular/`, so committing any Angular file would change what ships. Stock adjust no longer needs the Angular `storeId: 1` change: the backend again accepts a missing `storeId` (single-store fallback, 400 otherwise).

Angular working-tree changes known to the assistant (all left uncommitted, listed in `commit-plan/do-not-commit.txt`):

| File | What the change does |
|---|---|
| `admin-panel-angular/src/app/features/products/products-page.component.ts` | Stock-adjust request sends `storeId: 1` (not needed any more for this release; its spec `products-page.component.spec.ts` expects the old body, so leave both alone together) |
| `admin-panel-angular/src/app/features/inventory/inventory-page.component.ts` | Hybrid-count fields in the count entry model; "Expected" shows the value at count; POSTED entries disabled |
| `admin-panel-angular/src/app/features/reports/inventory-reports-page.component.ts` | Two new variance report columns |
| `admin-panel-angular/src/assets/i18n/en.json`, `km.json` | New report column keys; reworded count labels |

Also Angular, but a tracked test artifact rather than a change: `admin-panel-angular/playwright-report/index.html` (the earlier plan untracked it; that command is removed so no Angular path is touched). Tell the Angular owner: `API_CHANGES.md` (product update now ignores `cost`; `storeId` and quantity rules) applies to them regardless; see `OPEN_ITEMS_FOR_HUMAN.md`.

## 6. Do NOT commit

**Listed in `commit-plan/do-not-commit.txt` (left out on purpose):**
```
.vscode/settings.json
MenaLeabTest/backend-spring-boot/.classpath
admin-panel-angular/src/app/features/inventory/inventory-page.component.ts
admin-panel-angular/src/app/features/products/products-page.component.ts
admin-panel-angular/src/app/features/reports/inventory-reports-page.component.ts
admin-panel-angular/src/assets/i18n/en.json
admin-panel-angular/src/assets/i18n/km.json
```

**Tracked but should not be** (the `git rm --cached` block in section 3; the removals are committed in commit 1).

**Suggested `.gitignore` additions** (commit 1 stages `.gitignore`; check whether these lines are already there):
```
*.bak
.env.prod
.env.uat
.env.qrmenu
.env.local
**/playwright-report/
**/test-results/
.vscode/
```

**Never commit:** `.env.prod`, `.env.uat`, `.env.qrmenu`, `.env.local` or any file holding a credential; `.claude/settings.local.json`; build output (`target/`, `build/`, `.dart_tool/`, `node_modules/`); IDE files (`.classpath`, `.project`, `.settings/`, `.idea/`); `.vscode/settings.json` (its local change adds an absolute `/home/luffy/...` path); backups and dumps (`backups/`, `*.sql` exports, `phannyy_export.sql`); `uploads/`. Also do not touch the `pom.xml` Flyway plugin block that holds the development default login (commit 1 stages `pom.xml` as a whole; the block is unchanged by this work).

**The stash stays untouched** (1 entry): none of the commands above uses it.

## 7. What I could not do

- Verify that each commit builds alone, or the hunk ownership inside shared backend files (irrelevant now that they travel in one commit, but a reviewer may still want it).
- Know about files git would treat differently from my simplified ignore reader: that is what 0.1 checks.
