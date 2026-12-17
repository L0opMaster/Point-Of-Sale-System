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

/**
 * Shifts &amp; Cash: every endpoint accepts its new granular permission OR the legacy one(s), so a role that only holds a legacy permission keeps
 * working; the Register's shared reads accept the new Register permissions. No database.
 */
class ShiftPermissionGuardsTest {

    private static Set<String> of(Class<?> controller, String method) {
        List<String> found = new ArrayList<>();
        for (Method m : controller.getDeclaredMethods()) {
            PreAuthorize pa = m.getAnnotation(PreAuthorize.class);
            if (pa != null && m.getName().equals(method)) found.add(pa.value());
        }
        assertEquals(1, found.size(), controller.getSimpleName() + "#" + method + " must have exactly one @PreAuthorize");
        Set<String> out = new TreeSet<>();
        Matcher m = Pattern.compile("'PERM_([A-Z_]+)'").matcher(found.get(0));
        while (m.find()) out.add(m.group(1));
        return out;
    }

    private static void exactly(Class<?> c, String method, String... expected) {
        assertEquals(new TreeSet<>(List.of(expected)), of(c, method), c.getSimpleName() + "#" + method);
    }

    @Test
    void openCloseAndForceCloseAcceptTheirActionOrTheLegacyPermissions() {
        exactly(ShiftController.class, "open", "SHIFTS_CURRENT_OPEN", "SHIFT_OPEN");
        // closing one's own shift and force-closing another's share the endpoint, so the force-close right must be let in too
        exactly(ShiftController.class, "close", "SHIFTS_CURRENT_CLOSE", "SHIFTS_CURRENT_FORCE_CLOSE", "SHIFT_CLOSE");
        exactly(ShiftController.class, "closePrecheck", "SHIFTS_CURRENT_CLOSE", "SHIFTS_CURRENT_FORCE_CLOSE", "SHIFT_CLOSE");
        // an open right never closes, a close right never opens
        assertFalse(of(ShiftController.class, "open").contains("SHIFTS_CURRENT_CLOSE"));
        assertFalse(of(ShiftController.class, "close").contains("SHIFTS_CURRENT_OPEN"));
    }

    @Test
    void variancesAcceptTheVarianceApprovalOrShiftManage() {
        for (String m : List.of("pendingApproval", "approveVariance", "rejectVariance")) {
            exactly(ShiftController.class, m, "SHIFTS_VARIANCE_APPROVE");
        }
    }

    @Test
    void theShiftListAndHistoryAcceptTheHistoryViewOrShiftManage() {
        for (String m : List.of("list", "history")) exactly(ShiftController.class, m, "SHIFTS_HISTORY_VIEW");
    }

    @Test
    void theRegisterAndPaymentScreensReadTheCurrentShiftWithTheirOwnPermissions() {
        Set<String> shared = Set.of("POS_REGISTER_VIEW", "POS_REGISTER_SELL", "POS_REGISTER_PAY", "SHIFTS_CURRENT_VIEW", "SHIFTS_CASH_VIEW");
        for (String m : List.of("getCurrentShift", "getActiveShift")) {
            assertTrue(of(ShiftController.class, m).containsAll(shared), m + " accepts " + of(ShiftController.class, m));
            // ... and the legacy ones it always took
            assertTrue(of(ShiftController.class, m).containsAll(Set.of("POS_REGISTER_PAY_LATER", "SHIFT_OPEN", "SHIFT_CLOSE")), m);
        }
        assertFalse(of(ShiftController.class, "getActiveShift").contains("SHIFT_MANAGE"), "SHIFT_MANAGE was purged (11.3)");
        assertFalse(of(ShiftController.class, "getCurrentShift").contains("SHIFT_MANAGE"));
        // reading the shift never opens a write
        assertFalse(of(ShiftController.class, "open").contains("POS_REGISTER_VIEW"));
    }

    @Test
    void theCashEventListIsSharedAndTheCreateAdmitsEveryCashRight() {
        exactly(ShiftController.class, "listCashEvents", "SHIFTS_CASH_VIEW", "SHIFTS_CURRENT_VIEW", "POS_REGISTER_VIEW", "POS_REGISTER_SELL", "POS_REGISTER_PAY", "POS_REGISTER_PAY_LATER");
        // the endpoint admits anyone holding ANY cash right; the event's TYPE decides which one (CashEventService#create)
        exactly(ShiftController.class, "createCashEvent", "SHIFTS_CASH_IN", "SHIFTS_CASH_OUT", "SHIFTS_CASH_OPEN_DRAWER", "CASH_EVENT");
        // the over-limit exemption is NOT a way in: it only lifts the approval, it does not record anything by itself
        assertFalse(of(ShiftController.class, "createCashEvent").contains("SHIFTS_CASH_OUT_OVER_LIMIT"));
        assertFalse(of(ShiftController.class, "createCashEvent").contains("SHIFTS_CASH_VIEW"));
    }

    @Test
    void theXReportAcceptsItsViewAndTheLegacyPermissions() {
        exactly(XReportController.class, "current", "SHIFTS_XREPORT_VIEW");
        exactly(XReportController.class, "forShift", "SHIFTS_XREPORT_VIEW", "SHIFTS_REPORTS_VIEW_ALL");
    }

    @Test
    void theZReportAndTheDailyCloseAcceptTheirPermissionAndTheLegacyOnes() {
        for (String m : List.of("get", "history")) exactly(ZReportController.class, m, "SHIFTS_ZREPORT_VIEW");
        exactly(ZReportController.class, "dailyClose", "SHIFTS_ZREPORT_DAILY_CLOSE");
        // a Z report view alone does not open the store daily close
        assertFalse(of(ZReportController.class, "dailyClose").contains("SHIFTS_ZREPORT_VIEW"));
    }

    @Test
    void registersAndDevicesAcceptTheirActionsAndStillSettingsManageAndShiftManage() {
        exactly(RegisterController.class, "create", "SHIFTS_REGISTERS_MANAGE");
        exactly(RegisterController.class, "update", "SHIFTS_REGISTERS_MANAGE");
        exactly(DeviceController.class, "bind", "SHIFTS_REGISTERS_BIND_DEVICE");
        exactly(DeviceController.class, "unbind", "SHIFTS_REGISTERS_BIND_DEVICE");
        // binding a device is not creating a register, and the other way round
        assertFalse(of(RegisterController.class, "create").contains("SHIFTS_REGISTERS_BIND_DEVICE"));
        assertFalse(of(DeviceController.class, "bind").contains("SHIFTS_REGISTERS_MANAGE"));
        // the force-unbind of another device keeps its own device permissions
        exactly(RegisterController.class, "unbind", "DEVICE_TERMINATE", "DEVICE_TERMINATE_ALL");
    }

    @Test
    void theRegisterListIsSharedWithTheRegisterAndTheShiftScreens() {
        Set<String> list = of(RegisterController.class, "list");
        assertTrue(list.containsAll(Set.of("POS_REGISTER_VIEW", "SHIFTS_REGISTERS_VIEW", "SHIFTS_CURRENT_VIEW", "POS_REGISTER_PAY_LATER")), list.toString());
        assertTrue(of(DeviceController.class, "list").containsAll(Set.of("SHIFTS_REGISTERS_VIEW")));
    }

    @Test
    void raisingAnApprovalAndListingStoresAcceptTheNewShiftPermissions() {
        assertTrue(of(ApprovalController.class, "approve").containsAll(Set.of("CASH_EVENT", "SHIFTS_CASH_OUT")));
        assertTrue(of(StoreController.class, "list").containsAll(Set.of("SHIFTS_CURRENT_VIEW", "SHIFTS_REGISTERS_VIEW", "SHIFTS_REGISTERS_MANAGE")));
    }
}
