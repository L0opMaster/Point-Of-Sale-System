package com.kaknnea.pos.service;

import com.kaknnea.pos.domain.BusinessSettings;
import com.kaknnea.pos.domain.StoreSettings;
import com.kaknnea.pos.repository.BusinessSettingsRepository;
import com.kaknnea.pos.repository.StoreSettingsRepository;
import com.kaknnea.pos.security.StoreAccessService;
import java.math.BigDecimal;
import java.util.Set;
import org.springframework.beans.BeanWrapper;
import org.springframework.beans.PropertyAccessorFactory;
import org.springframework.beans.factory.ObjectProvider;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

/**
 * THE place the settings that can differ per store are read (decision 26): the effective value is the store's own value when one is set,
 * else the company value (business_settings). A store with no row, or a NULL in its row, inherits. {@code storeId == null} means "no
 * store known" and gives the company value.
 */
@Service
public class SettingsResolver {

    public static final BigDecimal DEFAULT_DISCOUNT_LIMIT = new BigDecimal("10.00");
    public static final BigDecimal DEFAULT_CASH_OUT_LIMIT = new BigDecimal("100.00");
    public static final BigDecimal DEFAULT_REFUND_LIMIT = new BigDecimal("50.00");
    public static final int DEFAULT_ALERT_HOURS = 4;
    public static final int DEFAULT_STALE_MINUTES = 30;

    /** The receipt header and footer of a store (store value, else company value). */
    public record ReceiptHeader(String businessName, String address, String phone, String taxIdLine, String footer) {}

    private final StoreSettingsRepository storeSettings;
    private final BusinessSettingsRepository businessSettings;
    private final ObjectProvider<StoreAccessService> storeAccess;

    public SettingsResolver(StoreSettingsRepository storeSettings, BusinessSettingsRepository businessSettings,
            ObjectProvider<StoreAccessService> storeAccess) {
        this.storeSettings = storeSettings;
        this.businessSettings = businessSettings;
        this.storeAccess = storeAccess;
    }

    /** The store this request works in: its bound device's store or the caller's single store, else the only store; null when unclear (several stores). */
    @Transactional(readOnly = true)
    public Long currentStoreId() {
        try {
            StoreAccessService access = storeAccess.getIfAvailable();
            if (access == null) {
                return null;
            }
            Set<Long> permitted = access.permittedStoreIds();
            if (permitted.size() == 1) {
                return permitted.iterator().next();
            }
            return permitted.isEmpty() ? access.onlyStoreId() : null;
        } catch (RuntimeException e) {
            return null;
        }
    }

    /** The store's own value of {@code key}, or null when it inherits. */
    @Transactional(readOnly = true)
    public Object storeValue(SettingKey key, Long storeId) {
        if (storeId == null) {
            return null;
        }
        StoreSettings row = storeSettings.findById(storeId).orElse(null);
        return row == null ? null : PropertyAccessorFactory.forBeanPropertyAccess(row).getPropertyValue(key.key);
    }

    /** The company's value of {@code key}; null when the company has none (a store-only setting) or no settings row exists. */
    @Transactional(readOnly = true)
    public Object companyValue(SettingKey key) {
        if (key.companyProperty == null) {
            return null;
        }
        BusinessSettings company = businessSettings.findFirstByOrderByIdAsc().orElse(null);
        return company == null ? null : PropertyAccessorFactory.forBeanPropertyAccess(company).getPropertyValue(key.companyProperty);
    }

    /** The value that applies: the store's when set, else the company's. */
    @Transactional(readOnly = true)
    public Object effective(SettingKey key, Long storeId) {
        Object own = storeValue(key, storeId);
        return own != null ? own : companyValue(key);
    }

    /** Every store's own value of {@code key} that is set (for a coarse sweep cut-off). */
    @Transactional(readOnly = true)
    public java.util.List<Number> allStoreValues(SettingKey key) {
        java.util.List<Number> out = new java.util.ArrayList<>();
        for (StoreSettings row : storeSettings.findAll()) {
            Object v = PropertyAccessorFactory.forBeanPropertyAccess(row).getPropertyValue(key.key);
            if (v instanceof Number n) {
                out.add(n);
            }
        }
        return out;
    }

    /** Writes a company value (null is refused: the company always has one, except for store-only settings). */
    void setCompanyValue(BusinessSettings company, SettingKey key, Object value) {
        BeanWrapper w = PropertyAccessorFactory.forBeanPropertyAccess(company);
        w.setPropertyValue(key.companyProperty, value);
    }

    // ── typed readers: what the rest of the application calls ───────────

    public BigDecimal discountLimitPercent(Long storeId) {
        return decimal(SettingKey.DISCOUNT_LIMIT_PERCENT, storeId, DEFAULT_DISCOUNT_LIMIT);
    }

    public BigDecimal cashOutLimit(Long storeId) {
        return decimal(SettingKey.CASH_OUT_LIMIT, storeId, DEFAULT_CASH_OUT_LIMIT);
    }

    public BigDecimal refundApprovalLimit(Long storeId) {
        return decimal(SettingKey.REFUND_APPROVAL_LIMIT, storeId, DEFAULT_REFUND_LIMIT);
    }

    /** After this many hours an open ticket with no store is highlighted ("Needs a store"). */
    public int unassignedTicketAlertHours(Long storeId) {
        Object v = effective(SettingKey.UNASSIGNED_TICKET_ALERT_HOURS, storeId);
        return v instanceof Number n && n.intValue() > 0 ? n.intValue() : DEFAULT_ALERT_HOURS;
    }

    public int heldTicketStaleTimeoutMinutes(Long storeId) {
        Object v = effective(SettingKey.HELD_TICKET_STALE_TIMEOUT_MINUTES, storeId);
        return v instanceof Number n && n.intValue() > 0 ? n.intValue() : DEFAULT_STALE_MINUTES;
    }

    public boolean requireShift(Long storeId) {
        Object v = effective(SettingKey.REQUIRE_SHIFT_FOR_SALES, storeId);
        return !(v instanceof Boolean b) || b;
    }

    @Transactional(readOnly = true)
    public ReceiptHeader receiptHeader(Long storeId) {
        return new ReceiptHeader(
                (String) effective(SettingKey.DISPLAY_NAME, storeId),
                (String) effective(SettingKey.ADDRESS, storeId),
                (String) effective(SettingKey.PHONE, storeId),
                (String) effective(SettingKey.TAX_ID_LINE, storeId),
                (String) effective(SettingKey.RECEIPT_FOOTER, storeId));
    }

    private BigDecimal decimal(SettingKey key, Long storeId, BigDecimal fallback) {
        Object v = effective(key, storeId);
        return v instanceof BigDecimal d ? d : fallback;
    }
}
