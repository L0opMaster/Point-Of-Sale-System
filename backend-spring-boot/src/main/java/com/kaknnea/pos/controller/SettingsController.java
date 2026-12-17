package com.kaknnea.pos.controller;

import com.kaknnea.pos.exception.ActionForbiddenException;
import com.kaknnea.pos.security.StoreAccessService;
import com.kaknnea.pos.dto.SettingsDtos;
import com.kaknnea.pos.dto.UnitDtos;
import com.kaknnea.pos.service.SettingsPermissions;
import com.kaknnea.pos.service.SettingsService;
import com.kaknnea.pos.service.ShiftPermissions;
import jakarta.validation.Valid;
import java.util.List;
import org.springframework.data.domain.Page;
import org.springframework.http.HttpHeaders;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;

@RestController
@RequestMapping("/api/settings")
public class SettingsController {
    private final SettingsService settingsService;
    private final StoreAccessService storeAccess;

    public SettingsController(SettingsService settingsService, StoreAccessService storeAccess) {
        this.settingsService = settingsService;
        this.storeAccess = storeAccess;
    }

    /**
     * The writes guarded here change COMPANY-WIDE business data (company profile, tax, payment methods, currencies, invoice and general defaults,
     * printers), so they are for Top Management: a caller who holds the permission AND may use every store. No role name is consulted - the
     * permission is SETTINGS_COMPANY_DEFAULTS_MANAGE, or the endpoint's own granular permission
     * ({@code endpointPermissions}, e.g. SETTINGS_TAX_MANAGE for the tax rate), and the scope is {@link StoreAccessService#hasAllStoresAccess()}
     * (the OWNER role, or a member of every store). A branch manager holds the store-settings permission for their own store - they change store values
     * through {@code /api/settings/stores/{id}} (StoreSettingsController), never these endpoints. (The POS-operation writes - /pos, /pos-layout,
     * /open-tickets, /discount-presets - keep their own rules, and all-stores access for the company limits inside /pos.)
     */
    private void requireTopManagement(String... endpointPermissions) {
        List<String> accepted = new java.util.ArrayList<>(SettingsPermissions.COMPANY_DEFAULTS_MANAGE);
        accepted.addAll(List.of(endpointPermissions));
        if (!ShiftPermissions.callerHoldsAny(accepted) || !storeAccess.hasAllStoresAccess()) {
            // 403 with the reason (an AccessDeniedException would be answered with a bare "Access Denied")
            throw new ActionForbiddenException("Only Top Management can modify global company settings.");
        }
    }

    @GetMapping
    @PreAuthorize("hasAnyAuthority('PERM_SETTINGS_COMPANY_VIEW', 'PERM_SETTINGS_GENERAL_VIEW', 'PERM_SETTINGS_COMPANY_DEFAULTS_MANAGE')")
    public SettingsDtos.SettingsResponse get() {
        return settingsService.get();
    }

    @PutMapping
    @PreAuthorize("hasAnyAuthority('PERM_SETTINGS_COMPANY_DEFAULTS_MANAGE')")
    public SettingsDtos.SettingsResponse update(@Valid @RequestBody SettingsDtos.SettingsRequest request) {
        requireTopManagement();
        return settingsService.update(request);
    }

    @GetMapping("/business")
    @PreAuthorize("isAuthenticated()")
    public SettingsDtos.BusinessSettingsResponse getBusiness(@RequestParam(required = false) Long storeId) {
        return settingsService.getBusiness(storeId);
    }

    @PutMapping("/business")
    @PreAuthorize("hasAnyAuthority('PERM_SETTINGS_COMPANY_MANAGE', 'PERM_SETTINGS_COMPANY_DEFAULTS_MANAGE')")
    public SettingsDtos.BusinessSettingsResponse updateBusiness(@Valid @RequestBody SettingsDtos.BusinessSettingsRequest request) {
        requireTopManagement("SETTINGS_COMPANY_MANAGE");
        return settingsService.updateBusiness(request);
    }

    @GetMapping("/invoice")
    @PreAuthorize("isAuthenticated()")
    public SettingsDtos.InvoiceSettingsResponse getInvoice() {
        return settingsService.getInvoice();
    }

    @PutMapping("/invoice")
    @PreAuthorize("hasAnyAuthority('PERM_SETTINGS_COMPANY_DEFAULTS_MANAGE')")
    public SettingsDtos.InvoiceSettingsResponse updateInvoice(@Valid @RequestBody SettingsDtos.InvoiceSettingsRequest request) {
        requireTopManagement();
        return settingsService.updateInvoice(request);
    }

    @GetMapping("/public")
    public SettingsDtos.PublicSettingsResponse getPublic() {
        return settingsService.getPublic();
    }

    @GetMapping("/general")
    @PreAuthorize("isAuthenticated()")
    public SettingsDtos.GeneralSettingsResponse getGeneral() {
        return settingsService.getGeneral();
    }

    @PutMapping("/general")
    @PreAuthorize("hasAnyAuthority('PERM_SETTINGS_GENERAL_MANAGE')")
    public SettingsDtos.GeneralSettingsResponse updateGeneral(@RequestBody SettingsDtos.GeneralSettingsRequest request) {
        requireTopManagement("SETTINGS_GENERAL_MANAGE");
        return settingsService.updateGeneral(request);
    }

    @GetMapping("/company-profile")
    @PreAuthorize("hasAnyAuthority('PERM_SETTINGS_COMPANY_VIEW', 'PERM_SETTINGS_COMPANY_MANAGE')")
    public SettingsDtos.CompanyProfileSettingsResponse getCompanyProfile() {
        return settingsService.getCompanyProfile();
    }

    @PutMapping("/company-profile")
    @PreAuthorize("hasAnyAuthority('PERM_SETTINGS_COMPANY_MANAGE')")
    public SettingsDtos.CompanyProfileSettingsResponse updateCompanyProfile(
            @Valid @RequestBody SettingsDtos.CompanyProfileSettingsRequest request) {
        requireTopManagement("SETTINGS_COMPANY_MANAGE");
        return settingsService.updateCompanyProfile(request);
    }

    @GetMapping("/tax")
    @PreAuthorize("hasAnyAuthority('PERM_SETTINGS_TAX_VIEW', 'PERM_SETTINGS_TAX_MANAGE')")
    public SettingsDtos.TaxSettingsResponse getTax() {
        return settingsService.getTax();
    }

    @PutMapping("/tax")
    @PreAuthorize("hasAnyAuthority('PERM_SETTINGS_TAX_MANAGE')")
    public SettingsDtos.TaxSettingsResponse updateTax(@RequestBody SettingsDtos.TaxSettingsRequest request) {
        requireTopManagement("SETTINGS_TAX_MANAGE");
        return settingsService.updateTax(request);
    }

    @GetMapping("/printers")
    @PreAuthorize("hasAnyAuthority('PERM_SETTINGS_PRINTERS_VIEW', 'PERM_SETTINGS_PRINTERS_MANAGE')")
    public SettingsDtos.PrinterSettingsResponse getPrinters() {
        return settingsService.getPrinters();
    }

    @PutMapping("/printers")
    @PreAuthorize("hasAnyAuthority('PERM_SETTINGS_PRINTERS_MANAGE')")
    public SettingsDtos.PrinterSettingsResponse updatePrinters(@RequestBody SettingsDtos.PrinterSettingsRequest request) {
        requireTopManagement("SETTINGS_PRINTERS_MANAGE");
        return settingsService.updatePrinters(request);
    }

    @GetMapping("/payment-methods")
    @PreAuthorize("hasAnyAuthority('PERM_SETTINGS_PAYMENT_METHODS_VIEW', 'PERM_SETTINGS_PAYMENT_METHODS_MANAGE', 'PERM_POS_REGISTER_VIEW')")
    public Page<SettingsDtos.PaymentMethodResponse> listPaymentMethods(
            @RequestParam(defaultValue = "") String q,
            @RequestParam(required = false) Boolean active,
            @RequestParam(defaultValue = "0") int page,
            @RequestParam(defaultValue = "20") int size) {
        return settingsService.listPaymentMethods(q, active, page, size);
    }

    @GetMapping("/payment-methods/{id}")
    @PreAuthorize("hasAnyAuthority('PERM_SETTINGS_PAYMENT_METHODS_VIEW', 'PERM_SETTINGS_PAYMENT_METHODS_MANAGE')")
    public SettingsDtos.PaymentMethodResponse getPaymentMethod(@PathVariable Long id) {
        return settingsService.getPaymentMethod(id);
    }

    @PostMapping("/payment-methods")
    @PreAuthorize("hasAnyAuthority('PERM_SETTINGS_PAYMENT_METHODS_MANAGE')")
    public SettingsDtos.PaymentMethodResponse createPaymentMethod(
            @Valid @RequestBody SettingsDtos.PaymentMethodRequest request) {
        requireTopManagement("SETTINGS_PAYMENT_METHODS_MANAGE");
        return settingsService.createPaymentMethod(request);
    }

    @PutMapping("/payment-methods/{id}")
    @PreAuthorize("hasAnyAuthority('PERM_SETTINGS_PAYMENT_METHODS_MANAGE')")
    public SettingsDtos.PaymentMethodResponse updatePaymentMethod(@PathVariable Long id,
            @Valid @RequestBody SettingsDtos.PaymentMethodRequest request) {
        requireTopManagement("SETTINGS_PAYMENT_METHODS_MANAGE");
        return settingsService.updatePaymentMethod(id, request);
    }

    @PatchMapping("/payment-methods/{id}/status")
    @PreAuthorize("hasAnyAuthority('PERM_SETTINGS_PAYMENT_METHODS_MANAGE')")
    public SettingsDtos.PaymentMethodResponse updatePaymentMethodStatus(@PathVariable Long id,
            @RequestBody SettingsDtos.PaymentMethodStatusRequest request) {
        requireTopManagement("SETTINGS_PAYMENT_METHODS_MANAGE");
        return settingsService.updatePaymentMethodStatus(id, request.isActive());
    }

    @GetMapping("/currencies")
    @PreAuthorize("isAuthenticated()")
    public Page<SettingsDtos.CurrencyResponse> listCurrencies(
            @RequestParam(defaultValue = "") String q,
            @RequestParam(required = false) Boolean active,
            @RequestParam(defaultValue = "0") int page,
            @RequestParam(defaultValue = "20") int size) {
        return settingsService.listCurrencies(q, active, page, size);
    }

    @GetMapping("/currencies/{id}")
    @PreAuthorize("hasAnyAuthority('PERM_SETTINGS_CURRENCIES_VIEW', 'PERM_SETTINGS_CURRENCIES_MANAGE')")
    public SettingsDtos.CurrencyResponse getCurrency(@PathVariable Long id) {
        return settingsService.getCurrency(id);
    }

    @PostMapping("/currencies")
    @PreAuthorize("hasAnyAuthority('PERM_SETTINGS_CURRENCIES_MANAGE')")
    public SettingsDtos.CurrencyResponse createCurrency(@Valid @RequestBody SettingsDtos.CurrencyRequest request) {
        requireTopManagement("SETTINGS_CURRENCIES_MANAGE");
        return settingsService.createCurrency(request);
    }

    @PutMapping("/currencies/{id}")
    @PreAuthorize("hasAnyAuthority('PERM_SETTINGS_CURRENCIES_MANAGE')")
    public SettingsDtos.CurrencyResponse updateCurrency(@PathVariable Long id,
            @Valid @RequestBody SettingsDtos.CurrencyRequest request) {
        requireTopManagement("SETTINGS_CURRENCIES_MANAGE");
        return settingsService.updateCurrency(id, request);
    }

    @PatchMapping("/currencies/{id}/status")
    @PreAuthorize("hasAnyAuthority('PERM_SETTINGS_CURRENCIES_MANAGE')")
    public SettingsDtos.CurrencyResponse updateCurrencyStatus(@PathVariable Long id,
            @RequestBody SettingsDtos.CurrencyStatusRequest request) {
        requireTopManagement("SETTINGS_CURRENCIES_MANAGE");
        return settingsService.updateCurrencyStatus(id, request.isActive());
    }

    @GetMapping("/units")
    @PreAuthorize("hasAnyAuthority('PERM_CATALOG_UNITS_VIEW')")
    public List<UnitDtos.UnitResponse> listUnits() {
        return settingsService.listUnits();
    }

    @GetMapping("/pos-layout")
    @PreAuthorize("hasAnyAuthority('PERM_SETTINGS_POS_VIEW', 'PERM_SETTINGS_POS_MANAGE')")
    public SettingsDtos.PosLayoutSettingsResponse getPosLayout() {
        return settingsService.getPosLayout();
    }

    @PutMapping("/pos-layout")
    @PreAuthorize("hasAnyAuthority('PERM_SETTINGS_POS_MANAGE')")
    public SettingsDtos.PosLayoutSettingsResponse updatePosLayout(
            @RequestBody SettingsDtos.PosLayoutSettingsRequest request) {
        return settingsService.updatePosLayout(request);
    }

    @GetMapping("/open-tickets")
    @PreAuthorize("hasAnyAuthority('PERM_SETTINGS_POS_VIEW', 'PERM_SETTINGS_POS_MANAGE')")
    public SettingsDtos.OpenTicketSettingsResponse getOpenTicketSettings() {
        return settingsService.getOpenTicketSettings();
    }

    @PutMapping("/open-tickets")
    @PreAuthorize("hasAnyAuthority('PERM_SETTINGS_POS_MANAGE')")
    public SettingsDtos.OpenTicketSettingsResponse updateOpenTicketSettings(
            @RequestBody SettingsDtos.OpenTicketSettingsRequest request) {
        return settingsService.updateOpenTicketSettings(request);
    }

    @GetMapping("/pos")
    @PreAuthorize("hasAnyAuthority('PERM_SETTINGS_POS_VIEW', 'PERM_SETTINGS_POS_MANAGE', 'PERM_POS_REGISTER_VIEW')")
    public SettingsDtos.PosSettingsResponse getPosSettings() {
        return settingsService.getPosSettings();
    }

    @PutMapping("/pos")
    @PreAuthorize("hasAnyAuthority('PERM_SETTINGS_POS_MANAGE')")
    public SettingsDtos.PosSettingsResponse updatePosSettings(
            @RequestBody SettingsDtos.PosSettingsRequest request) {
        return settingsService.updatePosSettings(request);
    }

    @GetMapping("/discount-presets")
    @PreAuthorize("hasAnyAuthority('PERM_SETTINGS_POS_VIEW', 'PERM_SETTINGS_POS_MANAGE', 'PERM_SETTINGS_POS_SECURITY_MANAGE', "
            + "'PERM_POS_REGISTER_VIEW')")
    public SettingsDtos.DiscountPresetsResponse getDiscountPresets() {
        return settingsService.getDiscountPresets();
    }

    @PutMapping("/discount-presets")
    @PreAuthorize("hasAnyAuthority('PERM_SETTINGS_POS_SECURITY_MANAGE')")
    public SettingsDtos.DiscountPresetsResponse updateDiscountPresets(
            @RequestBody SettingsDtos.DiscountPresetsRequest request) {
        return settingsService.updateDiscountPresets(request);
    }

    @GetMapping("/import-templates/{templateType}")
    @PreAuthorize("hasAnyAuthority('PERM_SETTINGS_GENERAL_VIEW', 'PERM_SETTINGS_GENERAL_MANAGE')")
    public ResponseEntity<byte[]> downloadImportTemplate(@PathVariable String templateType) {
        byte[] csv = settingsService.importTemplateCsv(templateType);
        return ResponseEntity.ok()
                .contentType(MediaType.parseMediaType("text/csv"))
                .header(HttpHeaders.CONTENT_DISPOSITION, "attachment; filename=\"" + templateType + "-template.csv\"")
                .body(csv);
    }
}
