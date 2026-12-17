package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotEquals;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.security.test.context.support.WithMockUser;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;

/**
 * Dining &amp; Tickets guards through the real security chain: the table bill can no longer be put on credit (or paid) by someone who only holds the
 * other right, the new permissions open what they should, and the legacy permissions the other apps rely on still do. A forbidden call answers 403;
 * an allowed one gets past the guard and fails later on the (deliberately missing) record, so the check is "not 403".
 */
@SpringBootTest
@AutoConfigureMockMvc
@TestPropertySource(locations = "classpath:application-test.properties")
class DiningPermissionsIntegrationTest {

    private static final long MISSING = 987654321L;
    private static final String CREDIT_BODY = "{\"customerId\":1}";
    private static final String COMBINED_CREDIT_BODY = "{\"sessionIds\":[" + MISSING + "],\"customerId\":1}";
    private static final String PAY_BODY = "{\"payments\":[{\"method\":\"CASH\",\"amount\":1}]}";
    private static final String COMBINED_PAY_BODY = "{\"sessionIds\":[" + MISSING + "],\"payments\":[{\"method\":\"CASH\",\"amount\":1}]}";

    @Autowired private MockMvc mockMvc;

    private int status(MockHttpServletRequestBuilder request) throws Exception {
        return mockMvc.perform(request).andReturn().getResponse().getStatus();
    }

    private static MockHttpServletRequestBuilder json(MockHttpServletRequestBuilder b, String body) {
        return b.contentType(MediaType.APPLICATION_JSON).content(body);
    }

    private void forbidden(MockHttpServletRequestBuilder request) throws Exception {
        assertEquals(403, status(request), request.toString());
    }

    private void allowed(MockHttpServletRequestBuilder request) throws Exception {
        int s = status(request);
        assertNotEquals(403, s, request + " was refused");
        assertNotEquals(401, s, request + " was not authenticated");
    }

    // ---- the Pay Later backdoor of the table bill

    @Test
    @WithMockUser(authorities = {"PERM_POS_REGISTER_VIEW", "PERM_POS_REGISTER_SELL", "PERM_POS_REGISTER_PAY", "PERM_DINING_TICKETS_VIEW"})
    void aUserWhoMayPayButNotPayLaterCannotPutATableOnCredit() throws Exception {
        forbidden(json(post("/api/pos/dining-sessions/" + MISSING + "/credit"), CREDIT_BODY));
        forbidden(json(post("/api/pos/dining-sessions/credit-combined"), COMBINED_CREDIT_BODY));
        // ... paying the same bill is still theirs
        allowed(json(post("/api/pos/dining-sessions/" + MISSING + "/pay"), PAY_BODY));
        allowed(json(post("/api/pos/dining-sessions/pay-combined"), COMBINED_PAY_BODY));
    }

    @Test
    @WithMockUser(authorities = {"PERM_POS_REGISTER_PAY_LATER"})
    void aUserWhoMayPayLaterCannotPayTheTableBillInCash() throws Exception {
        allowed(json(post("/api/pos/dining-sessions/" + MISSING + "/credit"), CREDIT_BODY));
        allowed(json(post("/api/pos/dining-sessions/credit-combined"), COMBINED_CREDIT_BODY));
        forbidden(json(post("/api/pos/dining-sessions/" + MISSING + "/pay"), PAY_BODY));
        forbidden(json(post("/api/pos/dining-sessions/pay-combined"), COMBINED_PAY_BODY));
    }

    @Test
    @WithMockUser(authorities = {"PERM_POS_SALE"})
    void theLegacyTillPermissionStillCreditsAndPaysATableBill() throws Exception {
        allowed(json(post("/api/pos/dining-sessions/" + MISSING + "/credit"), CREDIT_BODY));
        allowed(json(post("/api/pos/dining-sessions/credit-combined"), COMBINED_CREDIT_BODY));
        allowed(json(post("/api/pos/dining-sessions/" + MISSING + "/pay"), PAY_BODY));
        allowed(json(post("/api/pos/dining-sessions/pay-combined"), COMBINED_PAY_BODY));
    }

    @Test
    @WithMockUser(authorities = {"PERM_DINING_TICKETS_VIEW", "PERM_DINING_TICKETS_MOVE", "PERM_DINING_KITCHEN_SEND", "PERM_POS_REGISTER_VIEW"})
    void aTicketRightDoesNotOpenTheMoneyEndpoints() throws Exception {
        forbidden(json(post("/api/pos/dining-sessions/" + MISSING + "/credit"), CREDIT_BODY));
        forbidden(json(post("/api/pos/dining-sessions/" + MISSING + "/pay"), PAY_BODY));
    }

    // ---- shared reads

    @Test
    @WithMockUser(authorities = {"PERM_POS_REGISTER_VIEW"})
    void aRegisterViewAloneReadsTheFloorTheOpenBillsAndTheHeldTickets() throws Exception {
        for (String path : new String[] {"/api/tables/active", "/api/tables/stats", "/api/pos/dining-sessions/open", "/api/pos/held-tickets",
                "/api/pos/predefined-tickets", "/api/pos/predefined-tickets/occupancy"}) {
            allowed(get(path));
        }
        // ... and writes nothing
        forbidden(delete("/api/tables/" + MISSING));
        forbidden(post("/api/pos/held-tickets/" + MISSING + "/release"));
    }

    @Test
    @WithMockUser(authorities = {"PERM_DINING_RESERVATIONS_VIEW"})
    void reservationsCanReadTheTables() throws Exception {
        allowed(get("/api/tables/active"));
        allowed(get("/api/pos/reservations"));
        forbidden(post("/api/pos/reservations/" + MISSING + "/cancel"));
        forbidden(post("/api/pos/reservations/" + MISSING + "/arrive"));
    }

    // ---- tables

    @Test
    @WithMockUser(authorities = {"PERM_TABLE_MANAGE"})
    void aTableManageOnlyRoleCanNowWriteTables_theHistoricalMismatch() throws Exception {
        allowed(post("/api/tables/" + MISSING + "/qr-token"));
        allowed(post("/api/tables/" + MISSING + "/qr-token/regenerate"));
        allowed(delete("/api/tables/" + MISSING));
    }

    /** V206 retired PRODUCT_MANAGE: the name alone opens no table write (its former holders keep the DINING_TABLES_* rights V192 gave them). */
    @Test
    @WithMockUser(authorities = {"PERM_PRODUCT_MANAGE"})
    void theRetiredProductManageNameAloneWritesNoTable() throws Exception {
        forbidden(post("/api/tables/" + MISSING + "/qr-token"));
        forbidden(delete("/api/tables/" + MISSING));
    }

    @Test
    @WithMockUser(authorities = {"PERM_DINING_TABLES_QR", "PERM_DINING_TABLES_VIEW"})
    void eachTableActionIsItsOwnPermission() throws Exception {
        allowed(post("/api/tables/" + MISSING + "/qr-token"));
        forbidden(post("/api/tables/" + MISSING + "/qr-token/regenerate"));
        forbidden(delete("/api/tables/" + MISSING));
        allowed(get("/api/tables/active"));
    }

    @Test
    @WithMockUser(authorities = {"PERM_POS_SALE", "PERM_DINING_SESSION_VIEW"})
    void aTillUserCannotWriteTables() throws Exception {
        forbidden(post("/api/tables/" + MISSING + "/qr-token"));
        forbidden(delete("/api/tables/" + MISSING));
    }

    // ---- needs-store

    @Test
    @WithMockUser(authorities = {"PERM_DINING_TABLES_ASSIGN_STORE"})
    void theNeedsStoreListOpensForTheAssignStorePermission() throws Exception {
        assertEquals(200, status(get("/api/pos/needs-store")));
    }

    @Test
    @WithMockUser(authorities = {"PERM_TABLE_MANAGE"})
    void theLegacyTableManagePermissionStillOpensNeedsStore() throws Exception {
        assertEquals(200, status(get("/api/pos/needs-store")));
    }

    @Test
    @WithMockUser(authorities = {"PERM_DINING_TABLES_ASSIGN_STORE"})
    void aManagerWhoMayAssignAStoreOpensNeedsStore() throws Exception {
        assertEquals(200, status(get("/api/pos/needs-store")));
    }

    @Test
    @WithMockUser(authorities = {"PERM_REPORTS_VIEW", "TEST_NO_LEGACY_EXPANSION"})
    void theLegacyReportsViewIsNoLongerAManagerMarker() throws Exception {
        assertEquals(403, status(get("/api/pos/needs-store")));
    }

    @Test
    @WithMockUser(authorities = {"PERM_POS_SALE", "PERM_DINING_TABLES_VIEW", "PERM_DINING_TABLES_EDIT"})
    void aTillUserWithOtherTablePermissionsIsRefusedNeedsStore() throws Exception {
        assertEquals(403, status(get("/api/pos/needs-store")));
    }

    // ---- reservations

    @Test
    @WithMockUser(authorities = {"PERM_DINING_RESERVATIONS_ARRIVE", "PERM_DINING_RESERVATIONS_VIEW"})
    void eachReservationActionIsItsOwnPermission() throws Exception {
        allowed(post("/api/pos/reservations/" + MISSING + "/arrive"));
        allowed(post("/api/pos/reservations/" + MISSING + "/seat"));
        forbidden(post("/api/pos/reservations/" + MISSING + "/cancel"));
        forbidden(post("/api/pos/reservations/" + MISSING + "/no-show"));
    }

    @Test
    @WithMockUser(authorities = {"PERM_RESERVATION_MANAGE"})
    void theLegacyReservationManageStillDoesEverything() throws Exception {
        for (String action : new String[] {"arrive", "seat", "complete", "cancel", "no-show"}) {
            allowed(post("/api/pos/reservations/" + MISSING + "/" + action));
        }
        // the reservation list is the view's: RESERVATION_MANAGE never gave it
        assertEquals(403, status(get("/api/pos/reservations")));
    }

    // ---- held tickets and sessions

    @Test
    @WithMockUser(authorities = {"PERM_HELD_TICKET_RELEASE"})
    void theLegacyReleasePermissionStillReleasesAStuckTicket() throws Exception {
        allowed(post("/api/pos/held-tickets/" + MISSING + "/release"));
    }

    @Test
    @WithMockUser(authorities = {"PERM_DINING_TICKETS_RELEASE"})
    void theNewReleasePermissionReleasesAStuckTicket() throws Exception {
        allowed(post("/api/pos/held-tickets/" + MISSING + "/release"));
    }

    @Test
    @WithMockUser(authorities = {"PERM_DINING_TICKETS_VIEW", "PERM_DINING_TICKETS_VOID"})
    void theVoidPermissionDeletesATicketButAViewDoesNot() throws Exception {
        allowed(delete("/api/pos/held-tickets/" + MISSING));
    }

    @Test
    @WithMockUser(authorities = {"PERM_DINING_TICKETS_VIEW"})
    void aTicketsViewAloneCannotDeleteReleaseCloseOrMove() throws Exception {
        forbidden(delete("/api/pos/held-tickets/" + MISSING));
        forbidden(post("/api/pos/held-tickets/" + MISSING + "/release"));
        forbidden(post("/api/pos/dining-sessions/" + MISSING + "/close"));
        allowed(get("/api/pos/held-tickets"));
        allowed(get("/api/pos/dining-sessions/open"));
    }

    @Test
    @WithMockUser(authorities = {"PERM_DINING_TICKETS_CLOSE_SESSION"})
    void closingASessionAcceptsItsOwnPermission() throws Exception {
        allowed(post("/api/pos/dining-sessions/" + MISSING + "/close"));
    }

    @Test
    @WithMockUser(authorities = {"PERM_DINING_SESSION_MANAGE"})
    void theLegacyDiningSessionManageStillClosesAndReadsSessions() throws Exception {
        allowed(post("/api/pos/dining-sessions/" + MISSING + "/close"));
        // reading the sessions is the view's; DINING_SESSION_MANAGE gave moving and closing only (V192)
        assertEquals(403, status(get("/api/pos/dining-sessions/open")));
    }

    // ---- kitchen: the Kitchen Display and Waiter accounts hold POS_SALE

    @Test
    @WithMockUser(authorities = {"PERM_POS_SALE"})
    void theKitchenAndWaiterAppsKeepWorkingWithPosSale() throws Exception {
        allowed(get("/api/pos/kitchen-tickets"));
        allowed(get("/api/pos/kitchen-tickets/" + MISSING));
        // operating the board was never mapped from POS_SALE (V192 gave it view and send): the kitchen role (KITCHEN_OPERATE) does that
        for (String action : new String[] {"start-cooking", "finish", "cancel", "customer-received"}) {
            assertEquals(403, status(post("/api/pos/kitchen-tickets/" + MISSING + "/" + action)), action);
        }
        allowed(post("/api/pos/sales/" + MISSING + "/accept"));
        allowed(post("/api/pos/sales/" + MISSING + "/reject"));
        allowed(post("/api/pos/sales/" + MISSING + "/kitchen-ticket"));
        allowed(get("/api/pos/sales/" + MISSING + "/kitchen-ticket"));
    }

    @Test
    @WithMockUser(authorities = {"PERM_KITCHEN_OPERATE"})
    void theLegacyKitchenOperateRoleStillOperatesTheKitchen() throws Exception {
        allowed(get("/api/pos/kitchen-tickets"));
        allowed(post("/api/pos/kitchen-tickets/" + MISSING + "/finish"));
        allowed(post("/api/pos/kitchen-tickets/" + MISSING + "/cancel"));
    }

    @Test
    @WithMockUser(authorities = {"PERM_DINING_KITCHEN_VIEW"})
    void aKitchenViewReadsButDoesNotOperate() throws Exception {
        allowed(get("/api/pos/kitchen-tickets"));
        allowed(get("/api/pos/kitchen-tickets/" + MISSING));
        allowed(get("/api/pos/sales/" + MISSING + "/kitchen-ticket"));
        forbidden(post("/api/pos/kitchen-tickets/" + MISSING + "/start-cooking"));
        forbidden(post("/api/pos/kitchen-tickets/" + MISSING + "/finish"));
        forbidden(post("/api/pos/kitchen-tickets/" + MISSING + "/cancel"));
        forbidden(post("/api/pos/kitchen-tickets/" + MISSING + "/customer-received"));
        forbidden(post("/api/pos/sales/" + MISSING + "/kitchen-ticket"));
    }

    @Test
    @WithMockUser(authorities = {"PERM_DINING_KITCHEN_OPERATE", "PERM_DINING_KITCHEN_DELIVER"})
    void eachKitchenActionIsItsOwnPermission() throws Exception {
        allowed(post("/api/pos/kitchen-tickets/" + MISSING + "/start-cooking"));
        allowed(post("/api/pos/kitchen-tickets/" + MISSING + "/finish"));
        allowed(post("/api/pos/kitchen-tickets/" + MISSING + "/customer-received"));
        forbidden(post("/api/pos/kitchen-tickets/" + MISSING + "/cancel"));
        forbidden(post("/api/pos/sales/" + MISSING + "/accept"));
    }

    @Test
    @WithMockUser(authorities = {"PERM_DINING_KITCHEN_SEND"})
    void sendingToTheKitchenAcceptsItsOwnPermission() throws Exception {
        allowed(post("/api/pos/sales/" + MISSING + "/kitchen-ticket"));
        allowed(post("/api/pos/sales/" + MISSING + "/accept"));
        allowed(post("/api/pos/dining-sessions/" + MISSING + "/send-to-kitchen"));
        forbidden(post("/api/pos/kitchen-tickets/" + MISSING + "/finish"));
    }
}
