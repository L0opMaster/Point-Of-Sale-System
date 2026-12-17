package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.kaknnea.pos.service.CustomerPermissions;
import com.kaknnea.pos.service.DiningPermissions;
import com.kaknnea.pos.service.HrPermissions;
import com.kaknnea.pos.service.PosPermissions;
import com.kaknnea.pos.service.ReportPermissions;
import com.kaknnea.pos.service.SettingsPermissions;
import com.kaknnea.pos.service.ShiftPermissions;
import java.lang.reflect.Field;
import java.lang.reflect.Method;
import java.lang.reflect.Modifier;
import java.util.ArrayList;
import java.util.List;
import java.util.Set;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.config.BeanDefinition;
import org.springframework.context.annotation.ClassPathScanningCandidateComponentProvider;
import org.springframework.core.type.filter.AnnotationTypeFilter;
import org.springframework.expression.spel.standard.SpelExpressionParser;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.RestController;

/**
 * RBAC purge 11.3, and the retirement of the last broad legacy permissions (V205 / V206): the legacy permissions are gone from every guard and
 * every permission list, and every guard is still a valid expression (both purges rewrote them mechanically). Reads the compiled annotations and
 * constants, so it needs no database.
 */
class LegacyPermissionsPurgedTest {

    /** Purged everywhere: the 11.3 purge, and the seven names V205 / V206 retired (no guard and no permission row holds them any more). */
    private static final Set<String> PURGED = Set.of("POS_SALE", "REPORTS_VIEW", "SETTINGS_MANAGE", "SHIFT_MANAGE", "CUSTOMER_MANAGE", "CUSTOMER_VIEW",
            "CUSTOMER_CREDIT_MANAGE", "LOYALTY_MANAGE", "EMPLOYEE_MANAGE", "EMPLOYEE_VIEW", "USERS_MANAGE", "ROLE_MANAGE", "EXPENSE_MANAGE", "EXPENSE_VIEW",
            "EXPENSE_APPROVE", "TABLE_MANAGE", "KITCHEN_OPERATE", "RESERVATION_MANAGE", "DINING_SESSION_MANAGE", "PAYMENT_PROCESS", "INVENTORY_MANAGE",
            "PURCHASE_MANAGE",
            "PRODUCT_MANAGE", "SUPPLIER_MANAGE", "MODIFIER_MANAGE", "TRANSFER_MANAGE", "DISCOUNT_MANAGE", "CATEGORY_MANAGE", "INVENTORY_ADJUST");

    private static List<Class<?>> controllers() throws Exception {
        ClassPathScanningCandidateComponentProvider scanner = new ClassPathScanningCandidateComponentProvider(false);
        scanner.addIncludeFilter(new AnnotationTypeFilter(RestController.class));
        List<Class<?>> out = new ArrayList<>();
        for (BeanDefinition bd : scanner.findCandidateComponents("com.kaknnea.pos.controller")) {
            out.add(Class.forName(bd.getBeanClassName()));
        }
        return out;
    }

    private static Set<String> permsOf(String expression) {
        Set<String> out = new java.util.TreeSet<>();
        Matcher m = Pattern.compile("'PERM_([A-Z0-9_]+)'").matcher(expression);
        while (m.find()) out.add(m.group(1));
        return out;
    }

    private static List<String> guards(Class<?> c) {
        List<String> out = new ArrayList<>();
        PreAuthorize cls = c.getAnnotation(PreAuthorize.class);
        if (cls != null) out.add(cls.value());
        for (Method m : c.getDeclaredMethods()) {
            PreAuthorize pa = m.getAnnotation(PreAuthorize.class);
            if (pa != null) out.add(pa.value());
        }
        return out;
    }

    @Test
    void everyGuardIsAValidExpressionWithNoLegacyPermissionLeft() throws Exception {
        SpelExpressionParser parser = new SpelExpressionParser();
        int checked = 0;
        for (Class<?> c : controllers()) {
            for (String guard : guards(c)) {
                parser.parseExpression(guard); // throws on a broken expression
                assertFalse(guard.contains("hasAnyAuthority()") || guard.contains("hasAnyAuthority( )"), c.getSimpleName() + " has an empty authority list: " + guard);
                Set<String> perms = permsOf(guard);
                for (String legacy : PURGED) {
                    assertFalse(perms.contains(legacy), c.getSimpleName() + " still accepts the legacy " + legacy + ": " + guard);
                }
                checked++;
            }
        }
        assertTrue(checked > 300, "the scan reached the guards: " + checked);
    }

    @Test
    void noPermissionListHoldsALegacyName() throws Exception {
        int lists = 0;
        for (Class<?> c : List.of(ShiftPermissions.class, HrPermissions.class, SettingsPermissions.class, ReportPermissions.class,
                CustomerPermissions.class, PosPermissions.class, DiningPermissions.class)) {
            for (Field f : c.getDeclaredFields()) {
                if (!Modifier.isStatic(f.getModifiers()) || !List.class.isAssignableFrom(f.getType())) continue;
                f.setAccessible(true);
                for (Object name : (List<?>) f.get(null)) {
                    assertFalse(PURGED.contains(name), c.getSimpleName() + "." + f.getName() + " still lists " + name);
                }
                lists++;
            }
            for (Field f : c.getDeclaredFields()) {
                assertFalse(f.getName().equals("LEGACY"), c.getSimpleName() + " still carries a LEGACY constant");
            }
        }
        assertTrue(lists > 15);
    }

    @Test
    void theRulesTheStrippedMarkersFellBackTo() {
        assertEquals(List.of("SHIFTS_CURRENT_FORCE_CLOSE"), ShiftPermissions.FORCE_CLOSE);
        assertEquals(List.of("SHIFTS_REPORTS_VIEW_ALL"), ShiftPermissions.REPORTS_VIEW_ALL);
        assertEquals(List.of("POS_RECEIPTS_VIEW_ALL"), PosPermissions.RECEIPTS_VIEW_ALL);
        assertEquals(List.of("POS_RECEIPTS_REPRINT_ANY"), PosPermissions.RECEIPTS_REPRINT_ANY);
        assertEquals(List.of("DINING_TABLES_ASSIGN_STORE"), DiningPermissions.ASSIGN_STORE);
        assertEquals(List.of("SETTINGS_COMPANY_DEFAULTS_MANAGE"), SettingsPermissions.COMPANY_DEFAULTS_MANAGE);
        assertEquals(List.of("HR_EMPLOYEES_SALARY_VIEW"), HrPermissions.SALARY_VIEW);
        assertFalse(ReportPermissions.SCOPED_CALLERS.contains("REPORTS_VIEW"));
        assertTrue(ReportPermissions.SCOPED_CALLERS.containsAll(ReportPermissions.GRANULAR));
    }
}
