package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.kaknnea.pos.security.AuthConstants;
import java.lang.reflect.Method;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.TreeSet;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import org.junit.jupiter.api.Test;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.GetMapping;

/**
 * RBAC purge 11.2: the shared reads no longer list the legacy POS_SALE / REPORTS_VIEW - they list the register / report-category permissions
 * ({@link AuthConstants}) instead - and the endpoints that had no granular permission answer to the V199 ones only. Reads the {@code @PreAuthorize}
 * expressions, so it needs no database.
 */
class SharedReadGuardsPurgeTest {

    private static Set<String> perms(String expression) {
        Set<String> out = new TreeSet<>();
        Matcher m = Pattern.compile("'PERM_([A-Z_]+)'").matcher(expression);
        while (m.find()) out.add(m.group(1));
        return out;
    }

    private static Set<String> guard(Class<?> controller, String method) {
        List<String> found = new ArrayList<>();
        for (Method m : controller.getDeclaredMethods()) {
            PreAuthorize pa = m.getAnnotation(PreAuthorize.class);
            if (pa != null && m.getName().equals(method)) found.add(pa.value());
        }
        assertEquals(1, found.size(), controller.getSimpleName() + "#" + method + " must have exactly one @PreAuthorize");
        return perms(found.get(0));
    }

    private static Set<String> quoted(String authorities) {
        return perms(authorities);
    }

    @Test
    void theAuthoritiesStringsMatchTheLists() {
        assertEquals(new TreeSet<>(AuthConstants.ANY_POS_REGISTER), quoted(AuthConstants.ANY_POS_REGISTER_AUTHORITIES));
        assertEquals(new TreeSet<>(AuthConstants.ANY_REPORT_VIEW), quoted(AuthConstants.ANY_REPORT_VIEW_AUTHORITIES));
        assertEquals(4, AuthConstants.ANY_POS_REGISTER.size());
        assertEquals(8, AuthConstants.ANY_REPORT_VIEW.size());
        assertTrue(AuthConstants.ANY_REPORT_VIEW.stream().allMatch(p -> p.startsWith("REPORTS_") && p.endsWith("_VIEW")));
    }

    /** Every GET of these controllers: no POS_SALE, no REPORTS_VIEW. The one read that still needs the legacy valuation rule is named. */
    @Test
    void noSharedReadListsThePosSaleOrReportsViewLegacyPermissions() {
        List<Class<?>> controllers = List.of(ProductController.class, CategoryController.class, DiscountController.class, ModifierController.class,
                TableController.class, StoreController.class, RegisterController.class, ShiftController.class, PaymentMethodController.class,
                UnitController.class, SupplierController.class, PurchaseOrderController.class, PurchaseRfqController.class, PurchaseReturnController.class,
                GoodsReceiptController.class, PurchasingInsightsController.class, InventoryController.class);
        Set<String> notYet = Set.of("InventoryController#valuation"); // INVENTORY_MANAGE or REPORTS_VIEW, AND COST_VIEW: the inventory purge's
        int checked = 0;
        for (Class<?> c : controllers) {
            for (Method m : c.getDeclaredMethods()) {
                PreAuthorize pa = m.getAnnotation(PreAuthorize.class);
                if (pa == null || m.getAnnotation(GetMapping.class) == null) continue;
                if (notYet.contains(c.getSimpleName() + "#" + m.getName())) continue;
                Set<String> p = perms(pa.value());
                assertFalse(p.contains("POS_SALE"), c.getSimpleName() + "#" + m.getName() + " still lists POS_SALE: " + p);
                assertFalse(p.contains("REPORTS_VIEW"), c.getSimpleName() + "#" + m.getName() + " still lists REPORTS_VIEW: " + p);
                checked++;
            }
        }
        assertTrue(checked > 30, "the scan reached the guards: " + checked);
    }

    @Test
    void theRegisterAndReportReadsListTheirGroups() {
        for (String m : List.of("search", "posCatalog", "getById")) {
            Set<String> p = guard(ProductController.class, m);
            assertTrue(p.containsAll(AuthConstants.ANY_POS_REGISTER), m);
            assertTrue(p.containsAll(AuthConstants.ANY_REPORT_VIEW), m);
        }
        assertTrue(guard(CategoryController.class, "list").containsAll(AuthConstants.ANY_POS_REGISTER));
        assertTrue(guard(CategoryController.class, "list").containsAll(AuthConstants.ANY_REPORT_VIEW));
        assertTrue(guard(DiscountController.class, "list").containsAll(AuthConstants.ANY_POS_REGISTER));
        assertTrue(guard(StoreController.class, "list").containsAll(AuthConstants.ANY_POS_REGISTER));
        assertTrue(guard(RegisterController.class, "list").containsAll(AuthConstants.ANY_POS_REGISTER));
        assertTrue(guard(PurchaseOrderController.class, "list").containsAll(AuthConstants.ANY_REPORT_VIEW));
        assertTrue(guard(InventoryController.class, "list").containsAll(AuthConstants.ANY_REPORT_VIEW));
        // the report groups never carry a write: the one POST of the attachments still has its own legacy rule
        assertFalse(guard(PurchaseAttachmentController.class, "create").containsAll(AuthConstants.ANY_REPORT_VIEW));
    }

    @Test
    void theGapFillerControllersAnswerToTheirV199PermissionsOnly() {
        for (String m : List.of("list", "create", "updateStatus", "updateDetails")) {
            assertEquals(Set.of("POS_DELIVERY_MANAGE"), guard(DeliveryNoteController.class, m), "delivery notes #" + m);
        }
        for (String m : List.of("list", "getById", "create", "update", "delete")) {
            assertEquals(Set.of("POS_RECURRING_INVOICE_MANAGE"), guard(RecurringInvoiceController.class, m), "recurring invoices #" + m);
        }
        Set<String> classGuard = perms(PredefinedTicketController.class.getAnnotation(PreAuthorize.class).value());
        assertEquals(Set.of("POS_PREDEFINED_TICKETS_MANAGE"), classGuard);
        for (String m : List.of("list", "occupancy")) {
            Set<String> p = guard(PredefinedTicketController.class, m);
            assertTrue(p.containsAll(AuthConstants.ANY_POS_REGISTER) && p.contains("DINING_TICKETS_VIEW") && p.contains("POS_PREDEFINED_TICKETS_MANAGE"), m + " " + p);
            assertFalse(p.contains("POS_SALE"));
        }
        for (Class<?> c : List.of(SupplierInvoiceController.class, SupplierPaymentController.class)) {
            Map<String, Set<String>> byMethod = new java.util.TreeMap<>();
            for (Method m : c.getDeclaredMethods()) {
                PreAuthorize pa = m.getAnnotation(PreAuthorize.class);
                if (pa != null) byMethod.put(m.getName(), perms(pa.value()));
            }
            assertFalse(byMethod.isEmpty());
            byMethod.forEach((name, p) -> assertTrue(
                    p.equals(Set.of("FINANCE_PAYABLES_VIEW")) || p.equals(Set.of("FINANCE_PAYABLES_MANAGE")),
                    c.getSimpleName() + "#" + name + " answers to the payables permissions only: " + p));
            assertTrue(byMethod.values().contains(Set.of("FINANCE_PAYABLES_VIEW")) && byMethod.values().contains(Set.of("FINANCE_PAYABLES_MANAGE")));
        }
        assertEquals(Set.of("FINANCE_PAYABLES_VIEW"), guard(SupplierInvoiceController.class, "list"));
        assertEquals(Set.of("FINANCE_PAYABLES_VIEW"), guard(SupplierInvoiceController.class, "matchCheck"));
        assertEquals(Set.of("FINANCE_PAYABLES_MANAGE"), guard(SupplierInvoiceController.class, "create"));
        assertEquals(Set.of("FINANCE_PAYABLES_MANAGE"), guard(SupplierPaymentController.class, "delete"));
    }
}
