package com.kaknnea.pos.service;

import com.kaknnea.pos.domain.BusinessSettings;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.StoreSettings;
import com.kaknnea.pos.dto.StoreSettingsDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.BusinessSettingsRepository;
import com.kaknnea.pos.repository.StoreSettingsRepository;
import java.math.BigDecimal;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import org.springframework.beans.BeanWrapper;
import org.springframework.beans.PropertyAccessorFactory;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

/**
 * Reads and writes the settings that can differ per store: the company values (business_settings) and a store's own values
 * (store_settings; NULL = inherit). Store access is checked with {@link StoreScopeGuard} (AUDIT logs, ENFORCE 403); the company values need
 * access to every store. Everything that USES a setting reads it through {@link SettingsResolver}.
 */
@Service
public class StoreSettingsService {

    private final StoreSettingsRepository storeSettings;
    private final BusinessSettingsRepository businessSettings;
    private final StoreScopeGuard storeScope;
    private final SettingsResolver resolver;
    private final AuditService auditService;
    private final com.kaknnea.pos.repository.UserRepository userRepository;
    private final DocumentNumberService documentNumbers;
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private org.springframework.cache.CacheManager cacheManager;

    public StoreSettingsService(StoreSettingsRepository storeSettings, BusinessSettingsRepository businessSettings, StoreScopeGuard storeScope,
            SettingsResolver resolver, AuditService auditService,
            com.kaknnea.pos.repository.UserRepository userRepository, DocumentNumberService documentNumbers) {
        this.userRepository = userRepository;
        this.documentNumbers = documentNumbers;
        this.storeSettings = storeSettings;
        this.businessSettings = businessSettings;
        this.storeScope = storeScope;
        this.resolver = resolver;
        this.auditService = auditService;
    }

    // ── store ───────────────────────────────────────────────────────────

    @Transactional
    public StoreSettingsDtos.StoreSettingsResponse getStore(Long storeId) {
        Store store = storeScope.authorize(storeId, "store settings");
        org.springframework.cache.Cache cache = cacheManager == null ? null
                : cacheManager.getCache(com.kaknnea.pos.config.CacheConfig.STORE_SETTINGS);
        String key = "store-" + store.getId();
        if (cache != null) {
            StoreSettingsDtos.StoreSettingsResponse cached = cache.get(key, StoreSettingsDtos.StoreSettingsResponse.class);
            if (cached != null) {
                return cached;
            }
        }
        StoreSettingsDtos.StoreSettingsResponse built = toResponse(store);
        if (cache != null) {
            cache.put(key, built);
        }
        return built;
    }

    @Transactional
    @org.springframework.cache.annotation.CacheEvict(
            cacheNames = {com.kaknnea.pos.config.CacheConfig.STORE_SETTINGS, com.kaknnea.pos.config.CacheConfig.BUSINESS_SETTINGS},
            allEntries = true)
    public StoreSettingsDtos.StoreSettingsResponse updateStore(Long storeId, StoreSettingsDtos.StoreSettingsRequest request) {
        Store store = storeScope.authorize(storeId, "store settings");
        requireLimitsPermissionWhenTouched(request.getValues() == null ? null : request.getValues().keySet(), request.getClear());
        StoreSettings row = storeSettings.findById(storeId).orElseGet(() -> {
            StoreSettings fresh = new StoreSettings();
            fresh.setStoreId(storeId);
            return fresh;
        });
        BeanWrapper w = PropertyAccessorFactory.forBeanPropertyAccess(row);
        Map<String, Object> changed = new LinkedHashMap<>();
        if (request.getValues() != null) {
            for (Map.Entry<String, Object> e : request.getValues().entrySet()) {
                SettingKey key = SettingKey.of(e.getKey());
                Object value = convert(key, e.getValue());
                if (key == SettingKey.INVOICE_PREFIX) {
                    // changes only the numbers issued from now on; documents already numbered keep their number
                    value = documentNumbers.validatePrefix((String) value, storeId);
                }
                w.setPropertyValue(key.key, value); // null (blank text) = inherit
                changed.put(key.key, value);
            }
        }
        if (request.getClear() != null) {
            for (String name : request.getClear()) {
                SettingKey key = SettingKey.of(name);
                w.setPropertyValue(key.key, null);
                changed.put(key.key, null);
            }
        }
        storeSettings.saveAndFlush(row);
        audit("STORE_SETTINGS_UPDATE", "StoreSettings", String.valueOf(storeId), changed);
        return toResponse(store);
    }

    /**
     * Just the theme colour of a store - what a terminal needs to paint its brand colour. Any signed-in user may read it for a store they may
     * use (no settings permission needed: a cashier's device has to load it too). Null when the store has none set.
     */
    @Transactional
    public StoreSettingsDtos.StoreThemeResponse getStoreTheme(Long storeId) {
        Store store = storeScope.authorize(storeId, "store theme");
        StoreSettingsDtos.StoreThemeResponse out = new StoreSettingsDtos.StoreThemeResponse();
        out.setStoreId(store.getId());
        Object color = resolver.storeValue(SettingKey.PRIMARY_COLOR, store.getId());
        out.setPrimaryColor(color == null ? null : color.toString());
        return out;
    }

    private StoreSettingsDtos.StoreSettingsResponse toResponse(Store store) {
        StoreSettingsDtos.StoreSettingsResponse out = new StoreSettingsDtos.StoreSettingsResponse();
        out.setStoreId(store.getId());
        out.setStoreName(store.getName());
        Map<String, StoreSettingsDtos.Field> fields = new LinkedHashMap<>();
        for (SettingKey key : SettingKey.values()) {
            StoreSettingsDtos.Field f = new StoreSettingsDtos.Field();
            Object own = resolver.storeValue(key, store.getId());
            Object company = resolver.companyValue(key);
            f.setValue(own);
            f.setInherited(own == null);
            f.setCompany(company);
            f.setEffective(own != null ? own : company);
            fields.put(key.key, f);
        }
        out.setFields(fields);
        return out;
    }

    /** The store a request means: the one sent, else the caller's (device, single store, the only store); several stores and none sent = choose. */
    private Long currentStoreOrAsk(Long sentStoreId) {
        Long id = sentStoreId != null ? sentStoreId : resolver.currentStoreId();
        if (id == null) {
            throw new ApiException("Choose a store (send storeId)");
        }
        return id;
    }

    @Transactional
    public StoreSettingsDtos.StoreSettingsResponse getCurrentStore(Long sentStoreId) {
        return getStore(currentStoreOrAsk(sentStoreId));
    }

    @Transactional
    @org.springframework.cache.annotation.CacheEvict(
            cacheNames = {com.kaknnea.pos.config.CacheConfig.STORE_SETTINGS, com.kaknnea.pos.config.CacheConfig.BUSINESS_SETTINGS},
            allEntries = true)
    public StoreSettingsDtos.StoreSettingsResponse updateCurrentStore(Long sentStoreId, StoreSettingsDtos.StoreSettingsRequest request) {
        return updateStore(currentStoreOrAsk(sentStoreId), request);
    }

    // ── company ─────────────────────────────────────────────────────────

    @Transactional
    public StoreSettingsDtos.CompanySettingsResponse getCompany() {
        storeScope.requireAllStores("company settings");
        org.springframework.cache.Cache cache = cacheManager == null ? null
                : cacheManager.getCache(com.kaknnea.pos.config.CacheConfig.STORE_SETTINGS);
        if (cache != null) {
            StoreSettingsDtos.CompanySettingsResponse cached = cache.get("company", StoreSettingsDtos.CompanySettingsResponse.class);
            if (cached != null) {
                return cached;
            }
        }
        StoreSettingsDtos.CompanySettingsResponse built = toCompanyResponse();
        if (cache != null) {
            cache.put("company", built);
        }
        return built;
    }

    @Transactional
    @org.springframework.cache.annotation.CacheEvict(
            cacheNames = {com.kaknnea.pos.config.CacheConfig.STORE_SETTINGS, com.kaknnea.pos.config.CacheConfig.BUSINESS_SETTINGS},
            allEntries = true)
    public StoreSettingsDtos.CompanySettingsResponse updateCompany(StoreSettingsDtos.CompanySettingsRequest request) {
        storeScope.requireAllStores("company settings");
        requireLimitsPermissionWhenTouched(request.getValues() == null ? null : request.getValues().keySet(), null);
        BusinessSettings company = businessSettings.findFirstByOrderByIdAsc().orElseThrow(() -> new ApiException("Company settings not found"));
        Map<String, Object> changed = new LinkedHashMap<>();
        if (request.getValues() != null) {
            for (Map.Entry<String, Object> e : request.getValues().entrySet()) {
                SettingKey key = SettingKey.of(e.getKey());
                if (key.companyProperty == null) {
                    throw new ApiException(key.key + " has no company value: set it per store");
                }
                Object value = convert(key, e.getValue());
                if (value == null) {
                    throw new ApiException("The company value of " + key.key + " cannot be empty");
                }
                resolver.setCompanyValue(company, key, key.type == SettingKey.Type.INT ? Integer.valueOf(((Number) value).intValue()) : value);
                changed.put(key.key, value);
            }
        }
        businessSettings.saveAndFlush(company);
        audit("COMPANY_SETTINGS_UPDATE", "BusinessSettings", String.valueOf(company.getId()), changed);
        return toCompanyResponse();
    }

    /**
     * The approval limits (discount, cash out, refund) need SETTINGS_LIMITS_MANAGE on top of the endpoint's own permission, whether they are
     * set or put back to "inherit" ({@code clear}). The other values of the same payload are not affected.
     */
    private static void requireLimitsPermissionWhenTouched(java.util.Collection<String> valueKeys, java.util.Collection<String> clearKeys) {
        boolean touched = false;
        for (java.util.Collection<String> keys : java.util.Arrays.asList(valueKeys, clearKeys)) {
            if (keys == null) {
                continue;
            }
            for (String name : keys) {
                SettingKey key = SettingKey.of(name);
                touched |= key == SettingKey.DISCOUNT_LIMIT_PERCENT || key == SettingKey.CASH_OUT_LIMIT || key == SettingKey.REFUND_APPROVAL_LIMIT;
            }
        }
        if (touched) {
            SettingsPermissions.require(SettingsPermissions.LIMITS_MANAGE, "the approval limits");
        }
    }

    private StoreSettingsDtos.CompanySettingsResponse toCompanyResponse() {
        StoreSettingsDtos.CompanySettingsResponse out = new StoreSettingsDtos.CompanySettingsResponse();
        Map<String, Object> values = new LinkedHashMap<>();
        for (SettingKey key : SettingKey.values()) {
            if (key.companyProperty != null) {
                values.put(key.key, resolver.companyValue(key));
            }
        }
        out.setValues(values);
        return out;
    }

    // ── values ──────────────────────────────────────────────────────────

    /** Converts and validates an incoming value; a blank text or null becomes null ("inherit"). */
    private Object convert(SettingKey key, Object raw) {
        if (raw == null) {
            return null;
        }
        try {
            switch (key.type) {
                case DECIMAL: {
                    BigDecimal v = new BigDecimal(raw.toString().trim());
                    if (v.signum() < 0 || (key == SettingKey.DISCOUNT_LIMIT_PERCENT && v.compareTo(new BigDecimal("100")) > 0)) {
                        throw new ApiException(key == SettingKey.DISCOUNT_LIMIT_PERCENT
                                ? "The discount limit must be between 0 and 100 percent" : key.key + " cannot be negative");
                    }
                    return v;
                }
                case INT: {
                    int v = new BigDecimal(raw.toString().trim()).intValueExact();
                    if (v < 1) {
                        throw new ApiException(key.key + " must be at least 1");
                    }
                    return v;
                }
                case BOOL:
                    if (raw instanceof Boolean b) {
                        return b;
                    }
                    if ("true".equalsIgnoreCase(raw.toString()) || "false".equalsIgnoreCase(raw.toString())) {
                        return Boolean.valueOf(raw.toString());
                    }
                    throw new ApiException(key.key + " must be true or false");
                default: {
                    String text = raw.toString().trim();
                    if (key == SettingKey.PRIMARY_COLOR) {
                        if (text.isEmpty()) {
                            return null;
                        }
                        if (!text.matches("^#[0-9A-Fa-f]{6}$")) {
                            throw new ApiException("primaryColor must be a hex colour like #00897B");
                        }
                        return text.toUpperCase(java.util.Locale.ROOT);
                    }
                    int max = key == SettingKey.PHONE ? 50 : 255;
                    if (text.length() > max) {
                        throw new ApiException(key.key + " is longer than " + max + " characters");
                    }
                    return text.isEmpty() ? null : text;
                }
            }
        } catch (NumberFormatException | ArithmeticException e) {
            throw new ApiException(key.key + " is not a valid number");
        }
    }

    private void audit(String action, String entity, String id, Map<String, Object> changed) {
        try {
            auditService.log(userRepository.findByEmail(com.kaknnea.pos.util.SecurityUtil.currentUsername()).orElse(null), action, entity, id, null, changed);
        } catch (RuntimeException ignored) {
            // the audit trail must never block a settings change
        }
    }
}
