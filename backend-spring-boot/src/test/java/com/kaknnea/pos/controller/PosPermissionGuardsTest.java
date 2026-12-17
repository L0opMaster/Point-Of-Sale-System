package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.lang.reflect.Method;
import java.util.ArrayList;
import java.util.List;
import java.util.Set;
import java.util.TreeSet;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import org.junit.jupiter.api.Test;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.PatchMapping;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.PutMapping;

/**
 * POS Register & Receipts: every endpoint accepts its new granular permission OR the legacy one, so external clients keep working;
 * the settings reads the register needs are open to a till user while every settings WRITE stays SETTINGS_MANAGE. No database.
 */
class PosPermissionGuardsTest {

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

    private static void accepts(Class<?> c, String method, String... expected) {
        Set<String> actual = perms(guard(c, method));
        for (String e : expected) assertTrue(actual.contains(e), c.getSimpleName() + "#" + method + " should accept " + e + " but accepts " + actual);
    }

    private static void exactly(Class<?> c, String method, String... expected) {
        assertEquals(new TreeSet<>(List.of(expected)), perms(guard(c, method)), c.getSimpleName() + "#" + method);
    }

    @Test
    void buildingASaleAcceptsSellOrPosSale() {
        for (String m : List.of("create", "update")) exactly(SaleController.class, m, "POS_REGISTER_SELL");
        for (String m : List.of("createCart", "getCart", "addItemToCart", "updateItemQuantity", "patchItem", "removeItemFromCart", "clearCart")) {
            exactly(CartController.class, m, "POS_REGISTER_SELL");
        }
    }

    @Test
    void takingPaymentAcceptsPayOrPosSale_payingLaterIsItsOwnRight() {
        exactly(SaleController.class, "pay", "POS_REGISTER_PAY");
        exactly(SaleController.class, "confirm", "POS_REGISTER_PAY");
        exactly(CartController.class, "completeCart", "POS_REGISTER_PAY");
        exactly(SaleController.class, "credit", "POS_REGISTER_PAY_LATER");
        assertFalse(perms(guard(SaleController.class, "pay")).contains("POS_REGISTER_PAY_LATER"));
        assertFalse(perms(guard(SaleController.class, "credit")).contains("POS_REGISTER_PAY"));
    }

    @Test
    void voidRestoreAndRefundStayCallableByATillUser_theRightOrAManagersTokenIsDecidedByThePolicyGate() {
        // a cashier must still be able to ASK (and then be given a manager's token): the controller lets any receipts / register user in
        accepts(SaleController.class, "voidSale", "POS_RECEIPTS_VOID", "POS_RECEIPTS_VIEW");
        accepts(SaleController.class, "restore", "POS_RECEIPTS_RESTORE", "POS_RECEIPTS_VIEW");
        accepts(SaleController.class, "refund", "POS_RECEIPTS_REFUND", "POS_RECEIPTS_VIEW", "POS_REFUND");
        // the old guard of the refund endpoint is kept as it was
        accepts(SaleController.class, "refund", "POS_REFUND");
    }

    @Test
    void receiptReadsServeTheRegisterAndTheReceiptsScreen() {
        for (String m : List.of("getById", "receipt", "billByNumber", "combinedBillByNumber", "invoicePdf", "emailInvoice", "listByActiveShift")) {
            exactly(SaleController.class, m, "POS_REGISTER_VIEW", "POS_RECEIPTS_VIEW");
        }
        exactly(SaleController.class, "listSales", "POS_RECEIPTS_VIEW", "POS_RECEIPTS_VIEW_ALL");
    }

    @Test
    void theApprovalEndpointIsReachableByEveryoneWhoCanRaiseAnApprovalRequest() {
        accepts(ApprovalController.class, "approve", "CASH_EVENT", "POS_REFUND",
                "POS_REGISTER_VIEW", "POS_RECEIPTS_VIEW", "POS_RECEIPTS_REFUND");
    }

    @Test
    void theOrderAuditLogAcceptsItsViewOrTheLegacyPermission() {
        exactly(OrderAuditLogController.class, "search", "POS_ORDER_AUDIT_VIEW", "ORDER_AUDIT_VIEW");
    }

    @Test
    void thePaymentsEndpointsKeepTheirLegacyPermissionAndGainTheNewOne() {
        exactly(PaymentController.class, "updatePayment", "POS_RECEIPTS_VOID", "VOID_SALE");
        exactly(PaymentController.class, "deletePayment", "POS_RECEIPTS_VOID", "VOID_SALE");
        exactly(PaymentController.class, "refundPayment", "POS_RECEIPTS_REFUND", "POS_REFUND");
        exactly(PaymentController.class, "createPayment", "POS_REGISTER_PAY"); // PAYMENT_PROCESS was purged (11.3): paying is the register's pay right
    }

    @Test
    void endpointsOutsideThisStepAreUntouched() {
        // holding a sale, estimates and deleting a sale belong to later steps (accept / reject / the kitchen ticket moved to
        // Dining & Tickets: see DiningPermissionGuardsTest; the repayment of a credit sale moved to Customers: see CustomerGranularPermissionsIntegrationTest)
        // (POS_SALE was purged in 11.3: holding, resuming, deleting and the estimates answer to the register's sell right, the reads to the register group)
        for (String m : List.of("hold", "holdPut", "resume", "deleteSale", "createEstimate", "sendEstimate", "acceptEstimate", "declineEstimate", "convertEstimateToSale")) {
            exactly(SaleController.class, m, "POS_REGISTER_SELL");
        }
        for (String m : List.of("listEstimates", "estimatePdf")) {
            exactly(SaleController.class, m, "POS_REGISTER_VIEW", "POS_REGISTER_SELL", "POS_REGISTER_PAY", "POS_REGISTER_PAY_LATER");
        }
    }

    @Test
    void theCashierReadsOfTheSettingsAreOpenToATillUser() {
        // the till users stay (Settings step 6.2 added the granular Settings view / manage permissions beside SETTINGS_MANAGE)
        exactly(SettingsController.class, "listPaymentMethods", "POS_REGISTER_VIEW",
                "SETTINGS_PAYMENT_METHODS_VIEW", "SETTINGS_PAYMENT_METHODS_MANAGE");
        exactly(SettingsController.class, "getPosSettings", "POS_REGISTER_VIEW",
                "SETTINGS_POS_VIEW", "SETTINGS_POS_MANAGE");
        exactly(SettingsController.class, "getDiscountPresets", "POS_REGISTER_VIEW",
                "SETTINGS_POS_VIEW", "SETTINGS_POS_MANAGE", "SETTINGS_POS_SECURITY_MANAGE");
    }

    @Test
    void everySettingsWriteStillNeedsSettingsManage() {
        int writes = 0;
        for (Method m : SettingsController.class.getDeclaredMethods()) {
            boolean write = m.isAnnotationPresent(PostMapping.class) || m.isAnnotationPresent(PutMapping.class)
                    || m.isAnnotationPresent(DeleteMapping.class) || m.isAnnotationPresent(PatchMapping.class);
            PreAuthorize pa = m.getAnnotation(PreAuthorize.class);
            if (!write || pa == null) continue;
            writes++;
            Set<String> p = perms(pa.value());
            assertFalse(p.contains("POS_REGISTER_VIEW") || p.contains("POS_SALE"), "SettingsController#" + m.getName() + " is a write: " + p);
        }
        assertTrue(writes > 5, "found the writes: " + writes);
    }

    @Test
    void noPosWriteAcceptsAViewOnly() {
        // a _VIEW alone never builds, pays, refunds, voids or restores: the endpoints that need a doing right also list POS_SALE
        // (the till's legacy right) - and only the till-facing void / restore / refund list the receipts view, by design (approval path)
        for (String m : List.of("create", "update", "pay", "confirm", "credit")) {
            Set<String> p = perms(guard(SaleController.class, m));
            assertFalse(p.contains("POS_REGISTER_VIEW") || p.contains("POS_RECEIPTS_VIEW"), m + " accepts a view: " + p);
        }
    }
}
