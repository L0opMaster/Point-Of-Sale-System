package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotEquals;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.user;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;

import java.util.Arrays;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.request.RequestPostProcessor;
import org.springframework.transaction.annotation.Transactional;

/**
 * POST /api/purchase-orders/{id}/{submit|approve|send|close|cancel} are separate endpoints, each behind its own permission. The order
 * id does not exist: a request that gets past the guard answers 400 "not found", one the guard refuses answers 403.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class PurchaseOrderActionGuardsIntegrationTest {

    @Autowired private MockMvc mockMvc;

    private static RequestPostProcessor as(String... authorities) {
        return user("po-guard@kaknnea.local").authorities(Arrays.stream(authorities).map(SimpleGrantedAuthority::new).toList());
    }

    private int status(String path, RequestPostProcessor who) throws Exception {
        return mockMvc.perform(post(path).with(who)).andReturn().getResponse().getStatus();
    }

    private static final long NO_SUCH_ORDER = 987654321L;

    private String po(String action) {
        return "/api/purchase-orders/" + NO_SUCH_ORDER + "/" + action;
    }

    @Test
    void createDoesNotApproveAndApproveDoesNotCancel() throws Exception {
        RequestPostProcessor creator = as("PERM_INV_PURCHASES_CREATE");
        for (String ok : new String[] {"submit", "send", "close"}) assertNotEquals(403, status(po(ok), creator), ok);
        assertEquals(403, status(po("approve"), creator));
        assertEquals(403, status(po("cancel"), creator));

        RequestPostProcessor approver = as("PERM_INV_PURCHASES_APPROVE");
        assertNotEquals(403, status(po("approve"), approver));
        for (String no : new String[] {"submit", "send", "close", "cancel"}) assertEquals(403, status(po(no), approver), no);

        RequestPostProcessor canceller = as("PERM_INV_PURCHASES_CANCEL");
        assertNotEquals(403, status(po("cancel"), canceller));
        assertEquals(403, status(po("approve"), canceller));
    }

    @Test
    void aViewOnlyHolderCannotRunAnyAction() throws Exception {
        RequestPostProcessor viewer = as("PERM_INV_PURCHASES_VIEW");
        for (String a : new String[] {"submit", "approve", "send", "close", "cancel"}) assertEquals(403, status(po(a), viewer), a);
    }

    @Test
    void theLegacyPermissionStillRunsEveryAction() throws Exception {
        RequestPostProcessor legacy = as("PERM_PURCHASE_MANAGE");
        for (String a : new String[] {"submit", "approve", "send", "close", "cancel"}) assertNotEquals(403, status(po(a), legacy), a);
    }

    @Test
    void noPermissionAndUnrelatedInventoryPermissionsAreRefused() throws Exception {
        for (String a : new String[] {"submit", "approve", "send", "close", "cancel"}) {
            assertEquals(403, status(po(a), as("PERM_INV_TRANSFERS_CREATE", "PERM_INVENTORY_MANAGE")), a);
            assertEquals(403, status(po(a), as()), a);
        }
    }

    @Test
    void anUnknownActionIsNotARouteAndNeverSucceeds() throws Exception {
        // no handler maps it any more (the app answers unmapped URLs with its generic error); what matters is that nothing runs
        int status = status(po("explode"), as("PERM_PURCHASE_MANAGE"));
        org.junit.jupiter.api.Assertions.assertTrue(status >= 400, "status " + status);
    }

    @Test
    void rfqsAreSplitTheSameWay() throws Exception {
        String rfq = "/api/purchase-rfqs/" + NO_SUCH_ORDER + "/";
        assertEquals(403, status(rfq + "approve", as("PERM_INV_PURCHASES_CREATE")));
        assertNotEquals(403, status(rfq + "approve", as("PERM_INV_PURCHASES_APPROVE")));
        assertNotEquals(403, status(rfq + "cancel", as("PERM_INV_PURCHASES_CANCEL")));
        assertNotEquals(403, status(rfq + "submit", as("PERM_PURCHASE_MANAGE")));
    }
}
