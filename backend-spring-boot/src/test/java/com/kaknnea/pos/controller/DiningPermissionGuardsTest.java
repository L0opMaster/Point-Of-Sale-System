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
 * Dining &amp; Tickets (Tables, Reservations, Held Tickets, Kitchen): every endpoint accepts its new granular permission OR the legacy one, so the
 * other apps (Kitchen Display, Waiter, mobile) keep working; the Pay Later / Pay leak of the table bill is closed. No database.
 */
class DiningPermissionGuardsTest {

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

    private static Set<String> of(Class<?> c, String method) {
        return perms(guard(c, method));
    }

    private static void exactly(Class<?> c, String method, String... expected) {
        assertEquals(new TreeSet<>(List.of(expected)), of(c, method), c.getSimpleName() + "#" + method);
    }

    private static void accepts(Class<?> c, String method, String... expected) {
        Set<String> actual = of(c, method);
        for (String e : expected) assertTrue(actual.contains(e), c.getSimpleName() + "#" + method + " should accept " + e + " but accepts " + actual);
    }

    // ---- the Pay / Pay Later leak of the table bill

    @Test
    void creditingATableBillNeedsPayLaterJustLikeCreditingASale() {
        exactly(DiningSessionController.class, "credit", "POS_REGISTER_PAY_LATER");
        exactly(DiningSessionController.class, "creditCombined", "POS_REGISTER_PAY_LATER");
        // ... and the same pair as the single-sale endpoint it mirrors
        assertEquals(of(SaleController.class, "credit"), of(DiningSessionController.class, "credit"));
        for (String m : List.of("credit", "creditCombined")) {
            assertFalse(of(DiningSessionController.class, m).contains("POS_REGISTER_PAY"), m + ": paying is not paying later");
        }
    }

    @Test
    void payingATableBillNeedsPayJustLikePayingASale() {
        for (String m : List.of("pay", "payCombined", "previewBill")) {
            exactly(DiningSessionController.class, m, "POS_REGISTER_PAY");
            assertFalse(of(DiningSessionController.class, m).contains("POS_REGISTER_PAY_LATER"), m);
        }
        assertEquals(of(SaleController.class, "pay"), of(DiningSessionController.class, "pay"));
    }

    // ---- tables

    @Test
    void everyTableWriteAcceptsTheNewActionAndBothLegacyPermissions() {
        exactly(TableController.class, "create", "DINING_TABLES_EDIT");
        exactly(TableController.class, "update", "DINING_TABLES_EDIT");
        exactly(TableController.class, "bulkUpdateStatus", "DINING_TABLES_EDIT");
        exactly(TableController.class, "delete", "DINING_TABLES_DELETE");
        exactly(TableController.class, "bulkDelete", "DINING_TABLES_DELETE");
        exactly(TableController.class, "getOrCreateQrToken", "DINING_TABLES_QR");
        exactly(TableController.class, "regenerateQrToken", "DINING_TABLES_QR_REGENERATE");
        exactly(TableController.class, "assignStore", "DINING_TABLES_ASSIGN_STORE");
    }

    @Test
    void aTableWriteNeverAcceptsAViewOrATillPermission() {
        for (Method m : TableController.class.getDeclaredMethods()) {
            boolean write = m.isAnnotationPresent(PostMapping.class) || m.isAnnotationPresent(PutMapping.class)
                    || m.isAnnotationPresent(DeleteMapping.class) || m.isAnnotationPresent(PatchMapping.class);
            if (!write) continue;
            Set<String> p = perms(m.getAnnotation(PreAuthorize.class).value());
            for (String bad : List.of("DINING_TABLES_VIEW", "DINING_TICKETS_VIEW", "DINING_RESERVATIONS_VIEW", "POS_REGISTER_VIEW", "POS_REGISTER_SELL")) {
                assertFalse(p.contains(bad), "TableController#" + m.getName() + " is a write and accepts " + bad);
            }
        }
    }

    @Test
    void theFloorPlanIsASharedRead() {
        for (String m : List.of("search", "listActive", "getStats")) {
            exactly(TableController.class, m, "DINING_TABLES_VIEW", "DINING_RESERVATIONS_VIEW", "DINING_TICKETS_VIEW", "POS_REGISTER_VIEW", "POS_REGISTER_SELL", "POS_REGISTER_PAY", "POS_REGISTER_PAY_LATER");
        }
        accepts(TableController.class, "getById", "DINING_TABLES_VIEW");
    }

    // ---- reservations

    @Test
    void reservationsUseTheirActionsAndStillAcceptReservationManage() {
        exactly(ReservationController.class, "list", "DINING_RESERVATIONS_VIEW", "RESERVATION_VIEW");
        exactly(ReservationController.class, "getById", "DINING_RESERVATIONS_VIEW", "RESERVATION_VIEW");
        exactly(ReservationController.class, "create", "DINING_RESERVATIONS_CREATE");
        for (String m : List.of("arrive", "seat", "complete")) exactly(ReservationController.class, m, "DINING_RESERVATIONS_ARRIVE");
        for (String m : List.of("cancel", "markNoShow")) exactly(ReservationController.class, m, "DINING_RESERVATIONS_CANCEL");
    }

    // ---- sessions and held tickets

    @Test
    void theSessionReadsAreShared() {
        for (String m : List.of("active", "openBills", "getById")) {
            exactly(DiningSessionController.class, m, "DINING_TICKETS_VIEW", "POS_REGISTER_VIEW", "DINING_TABLES_VIEW", "DINING_SESSION_VIEW");
        }
    }

    @Test
    void movingAndClosingASessionAcceptTheActionOrDiningSessionManage() {
        exactly(DiningSessionController.class, "moveTable", "DINING_TICKETS_MOVE");
        exactly(DiningSessionController.class, "close", "DINING_TICKETS_CLOSE_SESSION");
        exactly(DiningSessionController.class, "sendToKitchen", "DINING_KITCHEN_SEND");
    }

    @Test
    void heldTicketEndpointsUseTheirActionsWithTheLegacyFallbacks() {
        for (String m : List.of("list", "getById")) exactly(HeldTicketController.class, m, "DINING_TICKETS_VIEW", "POS_REGISTER_VIEW");
        for (String m : List.of("create", "update")) exactly(HeldTicketController.class, m, "POS_REGISTER_SELL");
        for (String m : List.of("move", "assign")) exactly(HeldTicketController.class, m, "DINING_TICKETS_MOVE");
        exactly(HeldTicketController.class, "release", "DINING_TICKETS_RELEASE", "HELD_TICKET_RELEASE");
        // a till user can still ASK to delete a ticket (an empty one needs nothing; a sent one needs the right or a manager's token)
        for (String m : List.of("delete", "voidTicket")) {
            accepts(HeldTicketController.class, m, "DINING_TICKETS_VOID", "VOID_SALE");
        }
    }

    @Test
    void splitAndMergeAreOnlyForTheirOwnPermission() {
        // no app calls these, and nothing legacy maps to the permission (MANAGER and OWNER hold it): a till user with POS_SALE is NOT let in
        for (String m : List.of("split", "merge")) exactly(HeldTicketController.class, m, "DINING_TICKETS_SPLIT_MERGE");
    }

    @Test
    void everyHeldTicketEndpointHasItsOwnGuard() {
        // the class-level POS_SALE guard is gone: a method without its own guard would be open to everybody signed in
        assertEquals(null, HeldTicketController.class.getAnnotation(PreAuthorize.class));
        for (Method m : HeldTicketController.class.getDeclaredMethods()) {
            if (java.lang.reflect.Modifier.isPublic(m.getModifiers())) {
                assertTrue(m.isAnnotationPresent(PreAuthorize.class), "HeldTicketController#" + m.getName() + " has no guard");
            }
        }
        // predefined tickets: the two reads are shared, the writes keep the class guard
        for (String m : List.of("list", "occupancy")) exactly(PredefinedTicketController.class, m, "DINING_TICKETS_VIEW", "POS_REGISTER_VIEW", "POS_REGISTER_SELL", "POS_REGISTER_PAY", "POS_REGISTER_PAY_LATER", "POS_PREDEFINED_TICKETS_MANAGE");
        assertEquals(Set.of("POS_PREDEFINED_TICKETS_MANAGE"), perms(PredefinedTicketController.class.getAnnotation(PreAuthorize.class).value()));
    }

    // ---- kitchen

    @Test
    void theKitchenEndpointsKeepPosSaleAndKitchenOperateForTheOtherApps() {
        // whoever may act on a ticket reads the board too
        for (String m : List.of("getById", "list")) {
            exactly(KitchenTicketController.class, m, "DINING_KITCHEN_VIEW", "DINING_KITCHEN_SEND", "DINING_KITCHEN_OPERATE", "DINING_KITCHEN_CANCEL", "DINING_KITCHEN_DELIVER");
        }
        for (String m : List.of("startCooking", "finish")) exactly(KitchenTicketController.class, m, "DINING_KITCHEN_OPERATE");
        exactly(KitchenTicketController.class, "cancel", "DINING_KITCHEN_CANCEL");
        exactly(KitchenTicketController.class, "markCustomerReceived", "DINING_KITCHEN_DELIVER");
        exactly(WaiterOrderController.class, "submit", "DINING_KITCHEN_SEND");
        for (String m : List.of("accept", "reject", "createKitchenTicket")) exactly(SaleController.class, m, "DINING_KITCHEN_SEND");
        exactly(SaleController.class, "getKitchenTicket", "DINING_KITCHEN_VIEW", "DINING_KITCHEN_SEND", "DINING_KITCHEN_OPERATE", "DINING_KITCHEN_CANCEL", "DINING_KITCHEN_DELIVER");
    }

    @Test
    void aKitchenViewAloneDoesNotOperateTheKitchen() {
        for (String m : List.of("startCooking", "finish", "cancel", "markCustomerReceived")) {
            assertFalse(of(KitchenTicketController.class, m).contains("DINING_KITCHEN_VIEW"), m);
        }
    }

    @Test
    void theKitchenAndWaiterAppsAnswerToTheKitchenPermissionsOnly() {
        // the Kitchen Display / Waiter accounts hold the DINING_KITCHEN_* permissions (V192); the legacy POS_SALE / KITCHEN_OPERATE were purged (11.3)
        for (String m : List.of("getById", "list", "startCooking", "finish", "cancel", "markCustomerReceived")) {
            assertFalse(of(KitchenTicketController.class, m).contains("POS_SALE"), "KitchenTicketController#" + m);
            assertFalse(of(KitchenTicketController.class, m).contains("KITCHEN_OPERATE"), "KitchenTicketController#" + m);
        }
        assertEquals(Set.of("DINING_KITCHEN_SEND"), of(WaiterOrderController.class, "submit"));
        assertEquals(Set.of("DINING_KITCHEN_SEND"), of(DiningSessionController.class, "sendToKitchen"));
    }
}
