package com.kaknnea.pos.service;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.kaknnea.pos.exception.ApiException;
import java.util.Arrays;
import java.util.List;
import java.util.Set;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.Test;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.security.core.context.SecurityContextHolder;

/**
 * Shifts &amp; Cash rules decided in code: each is the new permission first, then the legacy one; the cash-out over-limit rule and its approver
 * read the same list; the cash event TYPE picks the right. No database.
 */
class ShiftPermissionsTest {

    @AfterEach
    void clear() {
        SecurityContextHolder.clearContext();
    }

    private void signIn(String... permissions) {
        var authorities = Arrays.stream(permissions).map(p -> new SimpleGrantedAuthority("PERM_" + p)).toList();
        SecurityContextHolder.getContext().setAuthentication(new UsernamePasswordAuthenticationToken("u@k", "x", authorities));
    }

    @Test
    void theListsAreTheNewPermissionFirstThenTheLegacyOne() {
        assertEquals(List.of("SHIFTS_VARIANCE_APPROVE"), ShiftPermissions.VARIANCE_APPROVE);
        assertEquals(List.of("SHIFTS_CURRENT_FORCE_CLOSE"), ShiftPermissions.FORCE_CLOSE);
        assertEquals(List.of("SHIFTS_CASH_OUT_OVER_LIMIT"), ShiftPermissions.CASH_OUT_OVER_LIMIT);
        assertEquals(List.of("SHIFTS_REPORTS_VIEW_ALL"), ShiftPermissions.REPORTS_VIEW_ALL);
        assertEquals(List.of("SHIFTS_CASH_IN", "CASH_EVENT"), ShiftPermissions.CASH_IN);
        assertEquals(List.of("SHIFTS_CASH_OUT", "CASH_EVENT"), ShiftPermissions.CASH_OUT);
        assertEquals(List.of("SHIFTS_CASH_OPEN_DRAWER", "CASH_EVENT"), ShiftPermissions.CASH_OPEN_DRAWER);
    }

    @Test
    void theCashOutOverLimitRuleAndItsApproverAcceptTheNewPermissionOrShiftManage() {
        assertEquals(List.of("SHIFTS_CASH_OUT_OVER_LIMIT"), PolicyGate.Rule.CASH_OVER_LIMIT.permissions);
        assertEquals("CASH_EVENT_OVERLIMIT", PolicyGate.Rule.CASH_OVER_LIMIT.actionType);
        assertEquals(List.of("SHIFTS_CASH_OUT_OVER_LIMIT"), ApprovalService.REQUIRED_PERMISSION.get("CASH_EVENT_OVERLIMIT"));
        assertEquals(ShiftPermissions.CASH_OUT_OVER_LIMIT, PosPermissions.SHIFT_MANAGER, "the old name still resolves to the same list");
        // the CASH_EVENT right alone is NOT enough to be exempt from the limit or to approve someone else's cash-out
        assertFalse(ShiftPermissions.CASH_OUT_OVER_LIMIT.contains("CASH_EVENT"));
        assertFalse(ShiftPermissions.CASH_OUT_OVER_LIMIT.contains("SHIFTS_CASH_OUT"));
    }

    @Test
    void theCashEventTypePicksTheRight() {
        for (String t : List.of("CASH_IN", "PAID_IN")) assertEquals(ShiftPermissions.CASH_IN, CashEventService.rightFor(t), t);
        for (String t : List.of("CASH_OUT", "PAID_OUT")) assertEquals(ShiftPermissions.CASH_OUT, CashEventService.rightFor(t), t);
        assertEquals(ShiftPermissions.CASH_OPEN_DRAWER, CashEventService.rightFor("OPEN_DRAWER"));
        assertThrows(ApiException.class, () -> CashEventService.rightFor("SALE_CASH"), "only the manual types");
    }

    @Test
    void aCallerQualifiesWithAnyNameOfTheList_theNewOneOrTheLegacyOne() {
        signIn("SHIFTS_CASH_IN");
        assertTrue(ShiftPermissions.callerHoldsAny(ShiftPermissions.CASH_IN));
        assertFalse(ShiftPermissions.callerHoldsAny(ShiftPermissions.CASH_OUT));
        assertFalse(ShiftPermissions.callerHoldsAny(ShiftPermissions.CASH_OPEN_DRAWER));
        signIn("CASH_EVENT");
        assertTrue(ShiftPermissions.callerHoldsAny(ShiftPermissions.CASH_IN));
        assertTrue(ShiftPermissions.callerHoldsAny(ShiftPermissions.CASH_OUT));
        assertTrue(ShiftPermissions.callerHoldsAny(ShiftPermissions.CASH_OPEN_DRAWER));
        assertFalse(ShiftPermissions.callerHoldsAny(ShiftPermissions.VARIANCE_APPROVE), "CASH_EVENT is not a manager right");
        signIn("SHIFT_MANAGE");
        for (List<String> list : List.of(ShiftPermissions.VARIANCE_APPROVE, ShiftPermissions.FORCE_CLOSE, ShiftPermissions.CASH_OUT_OVER_LIMIT,
                ShiftPermissions.REPORTS_VIEW_ALL, ShiftPermissions.CASH_IN, ShiftPermissions.CASH_OUT, ShiftPermissions.CASH_OPEN_DRAWER)) {
            assertFalse(ShiftPermissions.callerHoldsAny(list), "SHIFT_MANAGE was purged (11.3): " + list);
        }
    }

    @Test
    void managingAnotherCashiersShiftIsNotGivenByReportsView_readingItIs() {
        signIn("REPORTS_VIEW");
        assertFalse(ShiftResolver.canManageAnyShift(), "a reports user reads shifts, never closes or works on them");
        assertFalse(ShiftResolver.mayViewAnyShiftReport(), "REPORTS_VIEW was purged (11.3); SHIFTS_REPORTS_VIEW_ALL is the right");
        signIn("SHIFTS_REPORTS_VIEW_ALL");
        assertFalse(ShiftResolver.canManageAnyShift());
        assertTrue(ShiftResolver.mayViewAnyShiftReport());
        signIn("SHIFTS_CURRENT_FORCE_CLOSE");
        assertTrue(ShiftResolver.canManageAnyShift());
        assertFalse(ShiftResolver.mayViewAnyShiftReport(), "force-closing is not reading reports");
        signIn("SHIFT_MANAGE");
        assertFalse(ShiftResolver.canManageAnyShift(), "SHIFT_MANAGE was purged (11.3)");
        assertFalse(ShiftResolver.mayViewAnyShiftReport());
        signIn("SHIFT_OPEN", "SHIFT_CLOSE", "CASH_EVENT");
        assertFalse(ShiftResolver.canManageAnyShift());
        assertFalse(ShiftResolver.mayViewAnyShiftReport());
    }

    @Test
    void holdsAnyReadsAPermissionSetWithoutThePrefix() {
        Set<String> held = Set.of("SHIFTS_VARIANCE_APPROVE");
        assertTrue(ShiftPermissions.holdsAny(held, ShiftPermissions.VARIANCE_APPROVE));
        assertFalse(ShiftPermissions.holdsAny(held, ShiftPermissions.FORCE_CLOSE));
        assertFalse(ShiftPermissions.holdsAny(Set.of(), ShiftPermissions.VARIANCE_APPROVE));
    }
}
