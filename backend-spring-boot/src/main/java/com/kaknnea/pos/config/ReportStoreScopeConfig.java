package com.kaknnea.pos.config;

import com.kaknnea.pos.service.ReportStoreScope;
import com.kaknnea.pos.service.StoreScopeGuard;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import org.springframework.context.annotation.Configuration;
import org.springframework.web.servlet.HandlerInterceptor;
import org.springframework.web.servlet.config.annotation.InterceptorRegistry;
import org.springframework.web.servlet.config.annotation.WebMvcConfigurer;

/**
 * Resolves the store of every STORE-SCOPED report once per request (see {@link StoreScopeGuard#resolveReportStore}) and hands it
 * to the report queries through {@link ReportStoreScope}. Reports whose data has no store (expenses, other income, payroll,
 * credit, profit and loss, ...) are deliberately not listed: they cannot be scoped yet.
 */
@Configuration
public class ReportStoreScopeConfig implements WebMvcConfigurer {

    /** The reports whose rows can be attributed to a store (through their shift, payment, stock movement or document). */
    static final String[] SCOPED = {
            "/api/reports/daily", "/api/reports/daily.csv", "/api/reports/top-products.csv", "/api/reports/cashiers.csv",
            "/api/reports/sales", "/api/reports/sales-summary", "/api/reports/sales-by-item", "/api/reports/sales-by-modifier",
            "/api/reports/discounts", "/api/reports/tax-report", "/api/reports/purchase-summary", "/api/reports/payment-in-out",
            "/api/reports/cogs", "/api/reports/tax", "/api/reports/monthly", "/api/reports/top-products",
            "/api/reports/payment-mix", "/api/reports/cashier-performance", "/api/reports/category-performance",
            "/api/reports/stock-movements", "/api/reports/stock-movements.csv",
            // finance (V180): rows carry a store tag, or a store derived from their shift / bill / movement
            "/api/reports/profit-loss", "/api/reports/income", "/api/reports/gross-profit", "/api/reports/expense",
            "/api/reports/purchase-cost", "/api/reports/payables", "/api/reports/cash-adjustments",
            "/api/reports/stock-adjustments-audit", "/api/reports/stock-count-variance",
            "/api/reports/audit-trail", "/api/reports/audit-category", "/api/reports/login-history",
            // step 12: the printed daily Z summary (it took no store at all)
            "/api/reports/daily-z-report.pdf"
    };

    private final StoreScopeGuard guard;
    private final ReportStoreScope scope;

    public ReportStoreScopeConfig(StoreScopeGuard guard, ReportStoreScope scope) {
        this.guard = guard;
        this.scope = scope;
    }

    @Override
    public void addInterceptors(InterceptorRegistry registry) {
        registry.addInterceptor(new HandlerInterceptor() {
            @Override
            public boolean preHandle(HttpServletRequest request, HttpServletResponse response, Object handler) {
                // Every permission a report guard accepts triggers the store filter - every REPORTS_*_VIEW / _EXPORT
                // (V196): a caller holding only a new one must not get unscoped, all-stores data (see ReportPermissions).
                if (org.springframework.security.core.context.SecurityContextHolder.getContext().getAuthentication() == null
                        || !com.kaknnea.pos.service.ReportPermissions.callerReachesScopedReports()) {
                    return true; // not signed in, or not allowed to read reports at all: the permission check answers (401 / 403)
                }
                Long sent = null;
                String raw = request.getParameter("storeId");
                // the three CSV exports never took a store parameter and still ignore one; they are scoped by the caller's own store
                if (request.getRequestURI().endsWith(".csv")) {
                    raw = null;
                }
                if (raw != null && !raw.isBlank()) {
                    try {
                        sent = Long.valueOf(raw.trim());
                    } catch (NumberFormatException ignored) {
                        // the controller's own binding answers 400 for a malformed id
                    }
                }
                scope.set(guard.resolveReportStore(sent, request.getRequestURI()));
                return true;
            }
        }).addPathPatterns(SCOPED);
    }
}
