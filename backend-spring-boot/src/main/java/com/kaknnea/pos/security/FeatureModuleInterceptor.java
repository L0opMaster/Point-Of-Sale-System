package com.kaknnea.pos.security;

import com.kaknnea.pos.service.FeatureModuleService;
import com.kaknnea.pos.util.RoleUtil;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import java.io.IOException;
import org.springframework.stereotype.Component;
import org.springframework.web.servlet.HandlerInterceptor;

/**
 * Zero-execution HTTP gate for vendor-controlled licensed feature modules.
 *
 * <p>Runs BEFORE any controller or service method executes. When {@code SUPER_ADMIN} has switched a
 * module OFF, every non-{@code SUPER_ADMIN} request targeting that module's API prefix is rejected
 * immediately with {@code 403 MODULE_DISABLED} so zero controller, repository, or service code runs.
 */
@Component
public class FeatureModuleInterceptor implements HandlerInterceptor {

    private final FeatureModuleService featureModuleService;

    public FeatureModuleInterceptor(FeatureModuleService featureModuleService) {
        this.featureModuleService = featureModuleService;
    }

    @Override
    public boolean preHandle(HttpServletRequest request, HttpServletResponse response, Object handler) throws IOException {
        if ("OPTIONS".equalsIgnoreCase(request.getMethod())) {
            return true;
        }
        if (RoleUtil.hasRole(RoleConstants.SUPER_ADMIN)) {
            return true;
        }
        String module = moduleForRequest(request.getMethod(), request.getRequestURI());
        if (module != null && !featureModuleService.isEnabled(module)) {
            response.setStatus(HttpServletResponse.SC_FORBIDDEN);
            response.setContentType("application/json");
            response.getWriter().write(
                    "{\"code\":\"MODULE_DISABLED\",\"module\":\"" + module
                            + "\",\"message\":\"Feature module " + module + " is not enabled\"}");
            return false;
        }
        return true;
    }

    /** Maps an HTTP method + API request path to its owning licensed module, or {@code null} for Always-ON Core POS routes. */
    public static String moduleForRequest(String method, String uri) {
        if (uri == null) {
            return null;
        }
        boolean isWrite = method != null && !method.equalsIgnoreCase("GET") && !method.equalsIgnoreCase("HEAD");
        // Self-service terminal / device management (keep GET /api/devices/current and GET /api/registers open for Core POS boot)
        if (uri.startsWith("/api/devices")) {
            if (uri.equals("/api/devices/current") && !isWrite) {
                return null;
            }
            return FeatureModuleService.SELF_SERVICE_TERMINALS;
        }
        if (isWrite && uri.startsWith("/api/registers")) {
            return FeatureModuleService.SELF_SERVICE_TERMINALS;
        }
        if (uri.startsWith("/api/stores/") && uri.endsWith("/unbind-all-devices")) {
            return FeatureModuleService.SELF_SERVICE_TERMINALS;
        }
        // Self-service branch management (keep GET /api/stores open for Store Switcher; gate transfer destinations under INVENTORY)
        if (uri.equals("/api/stores/destinations")) {
            return FeatureModuleService.INVENTORY;
        }
        if (isWrite && uri.startsWith("/api/stores")) {
            return FeatureModuleService.SELF_SERVICE_BRANCHES;
        }
        return moduleForPath(uri);
    }

    /** Maps an API request path to its owning licensed module, or {@code null} for Always-ON Core POS routes. */
    public static String moduleForPath(String uri) {
        if (uri == null) {
            return null;
        }
        // Purchasing (checked before generic inventory)
        if (uri.startsWith("/api/purchase-orders")
                || uri.startsWith("/api/purchase-returns")
                || uri.startsWith("/api/purchase-rfqs")
                || uri.startsWith("/api/purchase-attachments")
                || uri.startsWith("/api/purchasing")
                || uri.startsWith("/api/suppliers")
                || uri.startsWith("/api/supplier-catalog")
                || uri.startsWith("/api/supplier-invoices")
                || uri.startsWith("/api/supplier-payments")
                || uri.startsWith("/api/goods-receipts")
                || uri.startsWith("/api/daily-purchases")
                || uri.startsWith("/api/purchases")
                || uri.equals("/api/products/purchasable-catalog")
                || uri.startsWith("/api/reports/purchase-cost")
                || uri.startsWith("/api/reports/purchase-summary")) {
            return FeatureModuleService.PURCHASING;
        }
        // Inventory
        if (uri.startsWith("/api/inventory")
                || uri.startsWith("/api/product-conversions")
                || uri.startsWith("/api/production")
                || uri.equals("/api/products/inventory-catalog")
                || uri.startsWith("/api/reports/stock-movements")
                || uri.startsWith("/api/reports/stock-adjustments-audit")
                || uri.startsWith("/api/reports/stock-count-variance")
                || uri.startsWith("/api/reports/inventory")) {
            return FeatureModuleService.INVENTORY;
        }
        // Finance
        if (uri.startsWith("/api/expenses")
                || uri.startsWith("/api/expense-categories")
                || uri.startsWith("/api/other-income")
                || uri.startsWith("/api/income-categories")
                || uri.startsWith("/api/finance")
                || uri.startsWith("/api/owner/")
                || uri.startsWith("/api/reports/profit-loss")
                || uri.startsWith("/api/reports/gross-profit")
                || uri.startsWith("/api/reports/income")
                || uri.startsWith("/api/reports/cogs")
                || uri.startsWith("/api/reports/payment-in-out")
                || uri.startsWith("/api/reports/expense")
                || uri.startsWith("/api/reports/payables")
                || uri.startsWith("/api/reports/cash-adjustments")
                || uri.startsWith("/api/reports/finance")) {
            return FeatureModuleService.FINANCE;
        }
        // Customers & Loyalty
        if (uri.startsWith("/api/customers")
                || uri.startsWith("/api/loyalty")
                || uri.startsWith("/api/recurring-invoices")
                || uri.startsWith("/api/payments/customer/")
                || (uri.startsWith("/api/pos/sales/") && (uri.endsWith("/credit") || uri.endsWith("/repayments")))) {
            return FeatureModuleService.CUSTOMERS_LOYALTY;
        }
        // HR & Employees (decoupled from /api/users & /api/roles)
        if (uri.startsWith("/api/employees")
                || uri.startsWith("/api/employee-expenses")
                || uri.startsWith("/api/employee-advances")
                || uri.startsWith("/api/payroll-runs")
                || uri.startsWith("/api/departments")
                || uri.startsWith("/api/positions")) {
            return FeatureModuleService.HR_EMPLOYEES;
        }
        // Kitchen Display (checked BEFORE DINING_WAITER so send-to-kitchen / kitchen-ticket require KITCHEN_DISPLAY)
        if (uri.startsWith("/api/pos/kitchen-tickets")
                || (uri.startsWith("/api/pos/dining-sessions/") && uri.endsWith("/send-to-kitchen"))
                || (uri.startsWith("/api/pos/sales/") && uri.endsWith("/kitchen-ticket"))) {
            return FeatureModuleService.KITCHEN_DISPLAY;
        }
        // QR Menu (checked BEFORE DINING_WAITER so table QR token endpoints require QR_MENU)
        if (uri.startsWith("/api/public/qr")
                || (uri.startsWith("/api/tables/") && uri.contains("/qr-token"))) {
            return FeatureModuleService.QR_MENU;
        }
        // Dining Tables, Reservations, Held Tickets & Waiter
        if (uri.startsWith("/api/tables")
                || uri.startsWith("/api/pos/reservations")
                || uri.startsWith("/api/pos/dining-sessions")
                || uri.startsWith("/api/pos/open-tickets")
                || uri.startsWith("/api/pos/held-tickets")
                || uri.startsWith("/api/pos/waiter-orders")
                || uri.startsWith("/api/pos/predefined-tickets")
                || uri.equals("/api/pos/sales/pending-review-notifications")
                || uri.equals("/api/pos/sales/awaiting-kitchen")
                || (uri.startsWith("/api/pos/sales/") && (uri.endsWith("/accept") || uri.endsWith("/reject")))
                || uri.startsWith("/api/settings/open-tickets")
                || uri.startsWith("/api/waiter")) {
            return FeatureModuleService.DINING_WAITER;
        }
        // Client Activity Audit Logs (vendor-controlled; /api/platform/audit-logs stays SUPER_ADMIN always-ON)
        if ((uri.startsWith("/api/audit-logs") && !uri.equals("/api/audit-logs/client-event"))
                || uri.startsWith("/api/reports/audit")
                || uri.startsWith("/api/reports/login-history")) {
            return FeatureModuleService.AUDIT_LOGS;
        }
        return null;
    }
}
