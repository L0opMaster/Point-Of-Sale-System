package com.kaknnea.pos.service;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.ArgumentMatchers.*;
import static org.mockito.Mockito.*;

import com.kaknnea.pos.security.AuthorityService;
import com.kaknnea.pos.security.RoleConstants;
import java.util.List;
import org.junit.jupiter.api.Test;
import org.springframework.jdbc.core.JdbcTemplate;

class FeatureModuleAndSuperAdminTest {

    @Test
    void permissionMappingCoversAllModulesAndDecouplesUsersFromHr() {
        assertEquals(FeatureModuleService.PURCHASING, FeatureModuleService.moduleForPermission("INV_PURCHASES_VIEW"));
        assertEquals(FeatureModuleService.PURCHASING, FeatureModuleService.moduleForPermission("INV_SUPPLIERS_VIEW"));
        assertEquals(FeatureModuleService.INVENTORY, FeatureModuleService.moduleForPermission("INV_STOCK_LEVELS_VIEW"));
        assertEquals(FeatureModuleService.FINANCE, FeatureModuleService.moduleForPermission("FINANCE_EXPENSES_VIEW"));
        assertEquals(FeatureModuleService.FINANCE, FeatureModuleService.moduleForPermission("OWNER_REPORT_VIEW"));
        assertEquals(FeatureModuleService.CUSTOMERS_LOYALTY, FeatureModuleService.moduleForPermission("CUSTOMERS_LIST_VIEW"));
        assertEquals(FeatureModuleService.CUSTOMERS_LOYALTY, FeatureModuleService.moduleForPermission("POS_REGISTER_PAY_LATER"));
        assertEquals(FeatureModuleService.HR_EMPLOYEES, FeatureModuleService.moduleForPermission("HR_EMPLOYEES_VIEW"));
        assertEquals(FeatureModuleService.HR_EMPLOYEES, FeatureModuleService.moduleForPermission("PAYROLL_VIEW"));
        assertEquals(FeatureModuleService.HR_EMPLOYEES, FeatureModuleService.moduleForPermission("PAYROLL_MANAGE"));
        assertEquals(FeatureModuleService.KITCHEN_DISPLAY, FeatureModuleService.moduleForPermission("DINING_KITCHEN_OPERATE"));
        assertEquals(FeatureModuleService.DINING_WAITER, FeatureModuleService.moduleForPermission("DINING_KITCHEN_SEND"));
        assertEquals(FeatureModuleService.QR_MENU, FeatureModuleService.moduleForPermission("DINING_TABLES_QR"));
        // Core always-ON permissions return null
        assertNull(FeatureModuleService.moduleForPermission("POS_REGISTER_VIEW"));
        assertNull(FeatureModuleService.moduleForPermission("USERS_VIEW"));
        assertNull(FeatureModuleService.moduleForPermission("ROLES_VIEW"));
        assertNull(FeatureModuleService.moduleForPermission("CATALOG_ITEMS_VIEW"));
    }

    @Test
    void hardDependenciesCascadeOnEnableAndDisable() {
        JdbcTemplate jdbc = mock(JdbcTemplate.class);
        AuthorityService authorityService = mock(AuthorityService.class);
        when(jdbc.update(anyString(), any(), any(), any(), any())).thenReturn(1);
        when(jdbc.queryForList(anyString())).thenReturn(List.of());

        FeatureModuleService service = new FeatureModuleService(jdbc, authorityService);

        // Enabling PURCHASING must also enable INVENTORY
        service.setEnabled(FeatureModuleService.PURCHASING, true);
        verify(jdbc).update(contains("update company_feature_modules"), eq(true), any(), any(), eq(FeatureModuleService.PURCHASING));
        verify(jdbc).update(contains("update company_feature_modules"), eq(true), any(), any(), eq(FeatureModuleService.INVENTORY));

        // Disabling DINING_WAITER must also disable QR_MENU
        service.setEnabled(FeatureModuleService.DINING_WAITER, false);
        verify(jdbc).update(contains("update company_feature_modules"), eq(false), any(), any(), eq(FeatureModuleService.DINING_WAITER));
        verify(jdbc).update(contains("update company_feature_modules"), eq(false), any(), any(), eq(FeatureModuleService.QR_MENU));

        verify(authorityService, atLeast(2)).invalidateAll();
    }

    @Test
    void roleConstantsLockSuperAdminAndOwner() {
        assertTrue(RoleConstants.LOCKED_ROLES.contains(RoleConstants.SUPER_ADMIN));
        assertTrue(RoleConstants.LOCKED_ROLES.contains(RoleConstants.OWNER));
        assertFalse(RoleConstants.LOCKED_ROLES.contains(RoleConstants.SYSTEM_ADMIN));
        assertTrue(RoleConstants.PROTECTED_ROLES.contains(RoleConstants.SUPER_ADMIN));
    }

    @Test
    void featureModuleInterceptorMapsEveryModulePathAndSlicesPages() {
        assertEquals(FeatureModuleService.INVENTORY,
                com.kaknnea.pos.security.FeatureModuleInterceptor.moduleForPath("/api/inventory/stocks"));
        assertEquals(FeatureModuleService.PURCHASING,
                com.kaknnea.pos.security.FeatureModuleInterceptor.moduleForPath("/api/purchase-orders"));
        assertEquals(FeatureModuleService.FINANCE,
                com.kaknnea.pos.security.FeatureModuleInterceptor.moduleForPath("/api/expenses"));
        assertEquals(FeatureModuleService.CUSTOMERS_LOYALTY,
                com.kaknnea.pos.security.FeatureModuleInterceptor.moduleForPath("/api/loyalty/rewards"));
        assertEquals(FeatureModuleService.HR_EMPLOYEES,
                com.kaknnea.pos.security.FeatureModuleInterceptor.moduleForPath("/api/employees"));
        assertEquals(FeatureModuleService.KITCHEN_DISPLAY,
                com.kaknnea.pos.security.FeatureModuleInterceptor.moduleForPath("/api/pos/kitchen-tickets"));
        assertEquals(FeatureModuleService.DINING_WAITER,
                com.kaknnea.pos.security.FeatureModuleInterceptor.moduleForPath("/api/tables"));
        assertEquals(FeatureModuleService.QR_MENU,
                com.kaknnea.pos.security.FeatureModuleInterceptor.moduleForPath("/api/public/qr/categories"));
        assertNull(com.kaknnea.pos.security.FeatureModuleInterceptor.moduleForPath("/api/products"));
        assertNull(com.kaknnea.pos.security.FeatureModuleInterceptor.moduleForPath("/api/users"));

        var page = com.kaknnea.pos.dto.PageResponse.slice(List.of("a", "b", "c", "d", "e"), 1, 2);
        assertEquals(List.of("c", "d"), page.items());
        assertEquals(5, page.totalElements());
        assertEquals(3, page.totalPages());
        assertTrue(page.hasNext());
        assertTrue(page.hasPrevious());
    }
}
