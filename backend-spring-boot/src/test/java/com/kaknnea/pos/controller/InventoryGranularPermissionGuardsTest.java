package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.lang.reflect.Method;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.TreeSet;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import org.junit.jupiter.api.Test;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.PostMapping;

/**
 * RBAC refactor step 2: the 3-level inventory permissions (screen _VIEW, then sensitive actions). Every endpoint accepts its new
 * permission OR the legacy one(s) it had before, so the Angular and mobile clients keep working. Reads the {@code @PreAuthorize}
 * expressions, so it needs no database.
 */
class InventoryGranularPermissionGuardsTest {

    private static String guard(Class<?> controller, String method) {
        List<String> found = new ArrayList<>();
        for (Method m : controller.getDeclaredMethods()) {
            PreAuthorize pa = m.getAnnotation(PreAuthorize.class);
            if (pa != null && m.getName().equals(method)) found.add(pa.value());
        }
        assertEquals(1, found.size(), controller.getSimpleName() + "#" + method + " must have exactly one @PreAuthorize");
        return found.get(0);
    }

    private static Set<String> perms(String expression) {
        Set<String> out = new TreeSet<>();
        Matcher m = Pattern.compile("'PERM_([A-Z_]+)'").matcher(expression);
        while (m.find()) out.add(m.group(1));
        return out;
    }

    private static void accepts(Class<?> controller, String method, String... expected) {
        Set<String> actual = perms(guard(controller, method));
        for (String e : expected) assertTrue(actual.contains(e), controller.getSimpleName() + "#" + method + " should accept " + e + " but accepts " + actual);
    }

    @Test
    void stockAndCountEndpointsAcceptTheirScreenPermissionsAndTheLegacyOnes() {
        Class<?> c = InventoryController.class;
        accepts(c, "list", "INV_STOCK_LEVELS_VIEW", "INV_SUMMARY_VIEW", "REPORTS_SALES_VIEW", "REPORTS_STAFF_VIEW", "REPORTS_DAILY_VIEW", "REPORTS_TAXES_VIEW", "REPORTS_INVENTORY_VIEW", "REPORTS_FINANCE_VIEW", "REPORTS_PROFIT_VIEW", "REPORTS_AUDIT_VIEW");
        accepts(c, "stockIn", "INV_ADJUSTMENTS_STOCK_IN");
        accepts(c, "stockInAlias", "INV_ADJUSTMENTS_STOCK_IN");
        accepts(c, "adjust", "INV_ADJUSTMENTS_CREATE");
        accepts(c, "adjustAlias", "INV_ADJUSTMENTS_CREATE");
        accepts(c, "valuation", "INV_VALUATION_VIEW", "COST_VIEW");
        accepts(c, "counts", "INV_COUNTS_VIEW", "REPORTS_SALES_VIEW", "REPORTS_STAFF_VIEW", "REPORTS_DAILY_VIEW", "REPORTS_TAXES_VIEW", "REPORTS_INVENTORY_VIEW", "REPORTS_FINANCE_VIEW", "REPORTS_PROFIT_VIEW", "REPORTS_AUDIT_VIEW");
        accepts(c, "recordCount", "INV_COUNTS_ENTER");
        accepts(c, "postCount", "INV_COUNTS_POST");
        accepts(InventorySnapshotController.class, "snapshot", "INV_COUNTS_START");
        accepts(ProductConversionController.class, "execute", "INV_ADJUSTMENTS_CONVERT");
    }

    @Test
    void theSharedMovementsReadServesBothTheHistoryAndTheAdjustmentsScreen() {
        accepts(InventoryController.class, "movements", "INV_HISTORY_VIEW", "INV_ADJUSTMENTS_VIEW", "REPORTS_SALES_VIEW", "REPORTS_STAFF_VIEW", "REPORTS_DAILY_VIEW", "REPORTS_TAXES_VIEW", "REPORTS_INVENTORY_VIEW", "REPORTS_FINANCE_VIEW", "REPORTS_PROFIT_VIEW", "REPORTS_AUDIT_VIEW");
        assertFalse(perms(guard(InventoryController.class, "movements")).contains("INV_COUNTS_VIEW"), "only the two screens that show movements");
    }

    @Test
    void anActionPermissionOpensOnlyItsOwnEndpoint() {
        assertFalse(perms(guard(InventoryController.class, "postCount")).contains("INV_COUNTS_ENTER"));
        assertFalse(perms(guard(InventoryController.class, "recordCount")).contains("INV_COUNTS_POST"));
        assertFalse(perms(guard(StockTransferController.class, "complete")).contains("INV_TRANSFERS_CANCEL"));
        assertFalse(perms(guard(StockTransferController.class, "cancel")).contains("INV_TRANSFERS_COMPLETE"));
        assertFalse(perms(guard(ProductionController.class, "completeOrder")).contains("INV_PRODUCTION_START"));
        // a view never writes
        for (Class<?> c : List.of(StockTransferController.class, ProductionController.class, SupplierController.class)) {
            for (Method m : c.getDeclaredMethods()) {
                PreAuthorize pa = m.getAnnotation(PreAuthorize.class);
                if (pa != null && m.isAnnotationPresent(PostMapping.class)) {
                    assertFalse(perms(pa.value()).stream().anyMatch(p -> p.endsWith("_VIEW") && !m.getName().equals("checkAvailability")),
                            c.getSimpleName() + "#" + m.getName() + " is a write and must not accept a _VIEW permission");
                }
            }
        }
    }

    @Test
    void transfersAndProductionHaveOneGuardPerAction() {
        accepts(StockTransferController.class, "list", "INV_TRANSFERS_VIEW");
        accepts(StockTransferController.class, "create", "INV_TRANSFERS_CREATE");
        accepts(StockTransferController.class, "complete", "INV_TRANSFERS_COMPLETE");
        accepts(StockTransferController.class, "cancel", "INV_TRANSFERS_CANCEL");
        Class<?> p = ProductionController.class;
        accepts(p, "listRecipes", "INV_PRODUCTION_VIEW");
        for (String m : List.of("createRecipe", "updateRecipe", "deactivateRecipe")) accepts(p, m, "INV_PRODUCTION_RECIPE_MANAGE");
        accepts(p, "listOrders", "INV_PRODUCTION_VIEW");
        accepts(p, "createOrder", "INV_PRODUCTION_CREATE");
        accepts(p, "checkAvailability", "INV_PRODUCTION_CREATE");
        accepts(p, "startOrder", "INV_PRODUCTION_START");
        accepts(p, "completeOrder", "INV_PRODUCTION_COMPLETE");
        accepts(p, "cancelOrder", "INV_PRODUCTION_CANCEL");
    }

    @Test
    void purchaseOrderActionsAreSeparateEndpointsEachWithItsOwnPermission() throws Exception {
        Class<?> c = PurchaseOrderController.class;
        // the generic /{id}/{action} method is gone: no method takes the action as a path variable
        for (Method m : c.getDeclaredMethods()) {
            for (var params : m.getParameters()) {
                assertFalse("action".equals(params.getName()) && params.getType() == String.class, m.getName() + " still takes a free-form action");
            }
        }
        Map<String, String> routeToPerm = new LinkedHashMap<>();
        routeToPerm.put("submit", "INV_PURCHASES_CREATE");
        routeToPerm.put("approve", "INV_PURCHASES_APPROVE");
        routeToPerm.put("send", "INV_PURCHASES_CREATE");
        routeToPerm.put("close", "INV_PURCHASES_CREATE");
        routeToPerm.put("cancel", "INV_PURCHASES_CANCEL");
        routeToPerm.forEach((method, perm) -> {
            accepts(c, method, perm);
            assertEquals(Set.of(perm), perms(guard(c, method)), method + " must accept only its own permission and the legacy one");
            String path = null;
            for (Method m : c.getDeclaredMethods()) {
                if (m.getName().equals(method)) path = m.getAnnotation(PostMapping.class).value()[0];
            }
            assertEquals("/{id}/" + method, path);
        });
        accepts(c, "create", "INV_PURCHASES_CREATE");
        accepts(c, "update", "INV_PURCHASES_CREATE");
        accepts(c, "list", "INV_PURCHASES_VIEW", "REPORTS_SALES_VIEW", "REPORTS_STAFF_VIEW", "REPORTS_DAILY_VIEW", "REPORTS_TAXES_VIEW", "REPORTS_INVENTORY_VIEW", "REPORTS_FINANCE_VIEW", "REPORTS_PROFIT_VIEW", "REPORTS_AUDIT_VIEW");
        // RFQs follow the same split
        Class<?> r = PurchaseRfqController.class;
        accepts(r, "approve", "INV_PURCHASES_APPROVE");
        accepts(r, "cancel", "INV_PURCHASES_CANCEL");
        accepts(r, "submit", "INV_PURCHASES_CREATE");
        accepts(r, "convertToPurchaseOrder", "INV_PURCHASES_CREATE");
    }

    @Test
    void receiptsReturnsAndLegacyPurchasesUseTheirOwnActionPermission() {
        accepts(GoodsReceiptController.class, "create", "INV_PURCHASES_RECEIVE");
        accepts(PurchaseReturnController.class, "create", "INV_PURCHASES_RETURN");
        accepts(PurchaseController.class, "receive", "INV_PURCHASES_RECEIVE");
        accepts(PurchaseController.class, "create", "INV_PURCHASES_CREATE");
        accepts(GoodsReceiptController.class, "list", "INV_PURCHASES_VIEW");
        accepts(PurchasingInsightsController.class, "dashboard", "INV_PURCHASES_VIEW");
    }

    @Test
    void moneyStaysInFinanceNoInventoryPermissionPaysOrBooksSupplierBillsAndPayments() {
        assertEquals(Set.of("FINANCE_PAYABLES_MANAGE"), perms(guard(PurchaseController.class, "pay")));
        for (Class<?> c : List.of(SupplierInvoiceController.class, SupplierPaymentController.class)) {
            for (Method m : c.getDeclaredMethods()) {
                PreAuthorize pa = m.getAnnotation(PreAuthorize.class);
                if (pa != null) assertFalse(perms(pa.value()).stream().anyMatch(p -> p.startsWith("INV_")), c.getSimpleName() + "#" + m.getName());
            }
        }
    }

    @Test
    void suppliersAndDailyPurchasesSplitManageFromDelete() {
        accepts(SupplierController.class, "list", "INV_SUPPLIERS_VIEW", "INV_PURCHASES_VIEW", "REPORTS_SALES_VIEW", "REPORTS_STAFF_VIEW", "REPORTS_DAILY_VIEW", "REPORTS_TAXES_VIEW", "REPORTS_INVENTORY_VIEW", "REPORTS_FINANCE_VIEW", "REPORTS_PROFIT_VIEW", "REPORTS_AUDIT_VIEW");
        accepts(SupplierController.class, "create", "INV_SUPPLIERS_MANAGE");
        accepts(SupplierController.class, "update", "INV_SUPPLIERS_MANAGE");
        accepts(SupplierController.class, "delete", "INV_SUPPLIERS_DELETE");
        assertFalse(perms(guard(SupplierController.class, "delete")).contains("INV_SUPPLIERS_MANAGE"));
        accepts(SupplierCatalogController.class, "create", "INV_SUPPLIERS_MANAGE");
        accepts(DailyPurchaseController.class, "list", "INV_DAILY_PURCHASE_VIEW", "INV_SUMMARY_VIEW");
        accepts(DailyPurchaseController.class, "summary", "INV_DAILY_PURCHASE_VIEW", "INV_SUMMARY_VIEW");
        accepts(DailyPurchaseController.class, "create", "INV_DAILY_PURCHASE_MANAGE");
        accepts(DailyPurchaseController.class, "update", "INV_DAILY_PURCHASE_MANAGE");
        accepts(DailyPurchaseController.class, "delete", "INV_DAILY_PURCHASE_DELETE");
        assertFalse(perms(guard(DailyPurchaseController.class, "create")).contains("INV_SUMMARY_VIEW"), "the summary only reads");
    }

    @Test
    void theSummaryScreenReadsItsFeedsWithItsOwnViewPermission() {
        accepts(ReportController.class, "purchaseSummary", "INV_SUMMARY_VIEW");
        accepts(ReportController.class, "stockMovements", "INV_SUMMARY_VIEW");
        accepts(ReportController.class, "stockMovementsCsv", "INV_SUMMARY_VIEW");
    }

    @Test
    void storePickersAndProductCatalogsServeTheScreensThatNeedThem() {
        accepts(StoreController.class, "destinations", "INV_TRANSFERS_CREATE");
        accepts(StoreController.class, "list", "INV_TRANSFERS_VIEW", "STORE_MANAGE");
        accepts(ProductController.class, "inventoryCatalog", "INV_STOCK_LEVELS_VIEW", "INV_ADJUSTMENTS_VIEW", "INV_COUNTS_VIEW",
                "INV_TRANSFERS_VIEW", "INV_PRODUCTION_VIEW", "INV_SUMMARY_VIEW");
        accepts(ProductController.class, "purchasableCatalog", "INV_PURCHASES_VIEW");
    }

    @Test
    void noGuardStillUsesTheStep1Names() {
        Set<String> step1 = Set.of("INV_STOCK_LEVELS", "INV_PURCHASES", "INV_TRANSFERS", "INV_ADJUSTMENTS", "INV_COUNTS", "INV_PRODUCTION",
                "INV_SUPPLIERS", "INV_HISTORY", "INV_VALUATION", "INV_DAILY_PURCHASE", "INV_SUMMARY");
        List<Class<?>> all = List.of(InventoryController.class, InventorySnapshotController.class, StockTransferController.class,
                ProductionController.class, ProductConversionController.class, SupplierController.class, SupplierCatalogController.class,
                PurchaseController.class, PurchaseOrderController.class, PurchaseRfqController.class, PurchaseReturnController.class,
                GoodsReceiptController.class, PurchaseAttachmentController.class, DailyPurchaseController.class,
                PurchasingInsightsController.class, StoreController.class, ProductController.class, ReportController.class);
        for (Class<?> c : all) {
            for (Method m : c.getDeclaredMethods()) {
                PreAuthorize pa = m.getAnnotation(PreAuthorize.class);
                if (pa != null) {
                    Set<String> p = perms(pa.value());
                    p.retainAll(step1);
                    assertTrue(p.isEmpty(), c.getSimpleName() + "#" + m.getName() + " still uses " + p);
                }
            }
        }
    }

    /** D3 of the legacy retirement: supplier managers file purchase attachments without the right to create purchase orders. */
    @Test
    void attachmentUploadAcceptsPurchaseCreateOrSupplierManage_andNothingWider() {
        assertEquals(Set.of("INV_PURCHASES_CREATE", "INV_SUPPLIERS_MANAGE"), perms(guard(PurchaseAttachmentController.class, "create")));
        assertFalse(perms(guard(PurchaseOrderController.class, "create")).contains("INV_SUPPLIERS_MANAGE"),
                "supplier management still does not create purchase orders");
    }
}
