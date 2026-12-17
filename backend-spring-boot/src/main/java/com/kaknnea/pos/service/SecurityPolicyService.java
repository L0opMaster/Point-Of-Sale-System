package com.kaknnea.pos.service;

import java.math.BigDecimal;
import java.util.List;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Service;

/** The roles-release policy settings (system_settings). Read on every use: they are rarely read and must switch at once. */
@Service
public class SecurityPolicyService {

    public enum Mode { AUDIT, ENFORCE }

    public static final String KEY_MODE = "security.enforcement_mode";
    public static final String KEY_DISCOUNT_LIMIT = "security.discount_limit_percent";
    public static final String KEY_CASH_LIMIT = "security.cash_event_limit";
    public static final String KEY_APPROVAL_TTL = "security.approval_ttl_seconds";

    private final JdbcTemplate jdbc;

    public SecurityPolicyService(JdbcTemplate jdbc) {
        this.jdbc = jdbc;
    }

    private String setting(String key) {
        List<String> v = jdbc.queryForList("select setting_value from system_settings where setting_key = ?", String.class, key);
        return v.isEmpty() ? null : v.get(0);
    }

    /** ENFORCE unless the setting says AUDIT exactly: a missing or odd value never relaxes enforcement by accident. */
    public Mode mode() {
        return "AUDIT".equalsIgnoreCase(setting(KEY_MODE)) ? Mode.AUDIT : Mode.ENFORCE;
    }

    /** The store of the current request (bound device / single store); null when unclear. Resolved lazily: the resolver reaches PolicyGate, which reaches this class. */
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private org.springframework.beans.factory.ObjectProvider<SettingsResolver> resolver;

    private Long currentStore() {
        SettingsResolver r = resolver == null ? null : resolver.getIfAvailable();
        return r == null ? null : r.currentStoreId();
    }

    /** Percent a till user may discount without approval - the current store's value (else the company's). */
    public BigDecimal discountLimitPercent() {
        return discountLimitPercent(currentStore());
    }

    /** The same for a given store (the sale's, the shift's): the store's own value, else business_settings, else the V169 key, else 10. */
    public BigDecimal discountLimitPercent(Long storeId) {
        return limit("discount_limit_percent", decimal(KEY_DISCOUNT_LIMIT, new BigDecimal("10")), storeId);
    }

    /** Cash-out above this needs approval; in the store's currency. Else the V169 key, else 100. */
    public BigDecimal cashEventLimit() {
        return cashEventLimit(currentStore());
    }

    public BigDecimal cashEventLimit(Long storeId) {
        return limit("cash_out_limit", decimal(KEY_CASH_LIMIT, new BigDecimal("100")), storeId);
    }

    /** A holder of POS_REFUND refunds CASH up to this amount without a second person (50 if unreadable). */
    public BigDecimal refundApprovalLimit() {
        return refundApprovalLimit(currentStore());
    }

    public BigDecimal refundApprovalLimit(Long storeId) {
        return limit("refund_approval_limit", new BigDecimal("50"), storeId);
    }

    /** The store's own value of a limit column when it has one (store_settings), else the company value (business_settings), else the fallback. */
    private BigDecimal limit(String column, BigDecimal fallback, Long storeId) {
        if (storeId != null) {
            try {
                List<BigDecimal> own = jdbc.queryForList("select " + column + " from store_settings where store_id = ?", BigDecimal.class, storeId);
                if (!own.isEmpty() && own.get(0) != null) {
                    return own.get(0);
                }
            } catch (RuntimeException e) {
                // no store_settings yet (an older schema): the company value applies
            }
        }
        return storeLimit(column, fallback);
    }

    private BigDecimal storeLimit(String column, BigDecimal fallback) {
        try {
            List<BigDecimal> v = jdbc.queryForList("select " + column + " from business_settings order by id limit 1", BigDecimal.class);
            return v.isEmpty() || v.get(0) == null ? fallback : v.get(0);
        } catch (RuntimeException e) {
            return fallback;
        }
    }

    public int approvalTtlSeconds() {
        try {
            return Math.max(30, Math.min(900, Integer.parseInt(setting(KEY_APPROVAL_TTL).trim())));
        } catch (RuntimeException e) {
            return 120;
        }
    }

    private BigDecimal decimal(String key, BigDecimal fallback) {
        try {
            BigDecimal v = new BigDecimal(setting(key).trim());
            return v.signum() < 0 ? fallback : v;
        } catch (RuntimeException e) {
            return fallback;
        }
    }
}
