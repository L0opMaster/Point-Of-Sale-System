package com.kaknnea.pos.controller;

import com.kaknnea.pos.dto.StoreSettingsDtos;
import com.kaknnea.pos.service.StoreSettingsService;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

/**
 * Settings at two levels (decision 26). {@code /company}: the values every store inherits - write needs SETTINGS_COMPANY_DEFAULTS_MANAGE and
 * access to every store. {@code /stores/{id}}: one store's own values (NULL = inherit) - write needs SETTINGS_STORE_MANAGE and access to THAT
 * store (AUDIT logs, ENFORCE 403); reads need SETTINGS_STORE_VIEW. Setting or clearing an approval
 * limit (discount, cash out, refund) needs SETTINGS_LIMITS_MANAGE as well, checked in the service. A store value is put back to "use the company value" by listing it in {@code clear} (or sending blank text).
 */
@RestController
@RequestMapping("/api/settings")
public class StoreSettingsController {
    private final StoreSettingsService service;

    public StoreSettingsController(StoreSettingsService service) {
        this.service = service;
    }

    @GetMapping("/company")
    @PreAuthorize("hasAnyAuthority('PERM_SETTINGS_STORE_VIEW', 'PERM_SETTINGS_STORE_MANAGE', 'PERM_SETTINGS_COMPANY_DEFAULTS_MANAGE')")
    public StoreSettingsDtos.CompanySettingsResponse getCompany() {
        return service.getCompany();
    }

    @PutMapping("/company")
    @PreAuthorize("hasAnyAuthority('PERM_SETTINGS_COMPANY_DEFAULTS_MANAGE')")
    public StoreSettingsDtos.CompanySettingsResponse updateCompany(@RequestBody StoreSettingsDtos.CompanySettingsRequest request) {
        return service.updateCompany(request);
    }

    /** The settings of the store this request works in (the one sent, else the device's / the caller's single store). */
    @GetMapping("/store")
    @PreAuthorize("hasAnyAuthority('PERM_SETTINGS_STORE_VIEW', 'PERM_SETTINGS_STORE_MANAGE')")
    public StoreSettingsDtos.StoreSettingsResponse getCurrentStore(@RequestParam(required = false) Long storeId) {
        return service.getCurrentStore(storeId);
    }

    @PutMapping("/store")
    @PreAuthorize("hasAnyAuthority('PERM_SETTINGS_STORE_MANAGE')")
    public StoreSettingsDtos.StoreSettingsResponse updateCurrentStore(@RequestParam(required = false) Long storeId,
            @RequestBody StoreSettingsDtos.StoreSettingsRequest request) {
        return service.updateCurrentStore(storeId, request);
    }

    @GetMapping("/stores/{storeId}")
    @PreAuthorize("hasAnyAuthority('PERM_SETTINGS_STORE_VIEW', 'PERM_SETTINGS_STORE_MANAGE')")
    public StoreSettingsDtos.StoreSettingsResponse getStore(@PathVariable Long storeId) {
        return service.getStore(storeId);
    }

    /** The store's theme colour for any signed-in user who may use that store (a terminal loads it at startup). */
    @GetMapping("/stores/{storeId}/theme")
    @PreAuthorize("isAuthenticated()")
    public StoreSettingsDtos.StoreThemeResponse getStoreTheme(@PathVariable Long storeId) {
        return service.getStoreTheme(storeId);
    }

    @PutMapping("/stores/{storeId}")
    @PreAuthorize("hasAnyAuthority('PERM_SETTINGS_STORE_MANAGE')")
    public StoreSettingsDtos.StoreSettingsResponse updateStore(@PathVariable Long storeId, @RequestBody StoreSettingsDtos.StoreSettingsRequest request) {
        return service.updateStore(storeId, request);
    }
}
