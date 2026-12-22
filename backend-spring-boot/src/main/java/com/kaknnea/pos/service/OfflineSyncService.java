package com.kaknnea.pos.service;

import com.kaknnea.pos.domain.BusinessSettings;
import com.kaknnea.pos.domain.Category;
import com.kaknnea.pos.domain.CurrencySetting;
import com.kaknnea.pos.domain.Customer;
import com.kaknnea.pos.domain.PaymentMethod;
import com.kaknnea.pos.dto.OfflineSyncDtos;
import com.kaknnea.pos.dto.ProductDtos;
import com.kaknnea.pos.repository.BusinessSettingsRepository;
import com.kaknnea.pos.repository.CategoryRepository;
import com.kaknnea.pos.repository.CurrencySettingRepository;
import com.kaknnea.pos.repository.CustomerRepository;
import com.kaknnea.pos.repository.PaymentMethodRepository;
import com.kaknnea.pos.util.TaxCalculator;
import org.springframework.data.domain.Sort;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.math.BigDecimal;
import java.time.Instant;
import java.util.List;

/**
 * Coordinates offline-first POS bootstrap snapshots (catalog, categories, settings, payment methods,
 * customers) and delegates idempotent offline sale replay to {@link SaleService#syncOfflineSale}.
 */
@Service
public class OfflineSyncService {

    private final ProductService productService;
    private final CategoryRepository categoryRepository;
    private final PaymentMethodRepository paymentMethodRepository;
    private final CustomerRepository customerRepository;
    private final BusinessSettingsRepository businessSettingsRepository;
    private final CurrencySettingRepository currencySettingRepository;
    private final SettingsResolver settingsResolver;
    private final StoreScopeGuard storeScope;
    private final SaleService saleService;

    public OfflineSyncService(
            ProductService productService,
            CategoryRepository categoryRepository,
            PaymentMethodRepository paymentMethodRepository,
            CustomerRepository customerRepository,
            BusinessSettingsRepository businessSettingsRepository,
            CurrencySettingRepository currencySettingRepository,
            SettingsResolver settingsResolver,
            StoreScopeGuard storeScope,
            SaleService saleService) {
        this.productService = productService;
        this.categoryRepository = categoryRepository;
        this.paymentMethodRepository = paymentMethodRepository;
        this.customerRepository = customerRepository;
        this.businessSettingsRepository = businessSettingsRepository;
        this.currencySettingRepository = currencySettingRepository;
        this.settingsResolver = settingsResolver;
        this.storeScope = storeScope;
        this.saleService = saleService;
    }

    @Transactional(readOnly = true)
    public OfflineSyncDtos.OfflineBootstrapResponse bootstrap(Long requestedStoreId) {
        Long storeId = requestedStoreId != null
                ? storeScope.catalogStore(requestedStoreId)
                : storeScope.catalogStore(settingsResolver.currentStoreId());

        OfflineSyncDtos.OfflineBootstrapResponse response = new OfflineSyncDtos.OfflineBootstrapResponse();
        response.setGeneratedAt(Instant.now().toString());
        response.setStoreId(storeId);
        response.setSettings(buildSettingsSnapshot(storeId));

        List<OfflineSyncDtos.OfflineCategorySnapshot> categories = categoryRepository
                .findAll(Sort.by(Sort.Order.asc("nameEn"), Sort.Order.asc("id")))
                .stream()
                .filter(Category::isActive)
                .map(c -> {
                    OfflineSyncDtos.OfflineCategorySnapshot dto = new OfflineSyncDtos.OfflineCategorySnapshot();
                    dto.setId(c.getId());
                    dto.setNameEn(c.getNameEn());
                    dto.setNameKm(c.getNameKm());
                    dto.setActive(c.isActive());
                    return dto;
                })
                .toList();
        response.setCategories(categories);

        List<ProductDtos.ProductResponse> products = productService.posCatalog(storeId);
        response.setProducts(products);

        List<OfflineSyncDtos.OfflinePaymentMethodSnapshot> methods = paymentMethodRepository
                .findAllByOrderByDisplayOrderAscNameAsc()
                .stream()
                .filter(PaymentMethod::isActive)
                .map(m -> {
                    OfflineSyncDtos.OfflinePaymentMethodSnapshot dto = new OfflineSyncDtos.OfflinePaymentMethodSnapshot();
                    dto.setId(m.getId());
                    dto.setCode(m.getCode());
                    dto.setName(m.getName());
                    dto.setCash(m.isCash());
                    dto.setActive(m.isActive());
                    return dto;
                })
                .toList();
        response.setPaymentMethods(methods);

        List<OfflineSyncDtos.OfflineCustomerSnapshot> customers = customerRepository
                .findAll(Sort.by(Sort.Order.asc("id")))
                .stream()
                .filter(c -> c.getStatus() == null || !"INACTIVE".equalsIgnoreCase(c.getStatus()))
                .map(c -> {
                    OfflineSyncDtos.OfflineCustomerSnapshot dto = new OfflineSyncDtos.OfflineCustomerSnapshot();
                    dto.setId(c.getId());
                    dto.setCode(c.getCustomerCode());
                    dto.setDisplayName(firstNonBlank(c.getDisplayName(), c.getNameEn(), c.getNameKm(), c.getCustomerCode()));
                    dto.setNameEn(c.getNameEn());
                    dto.setNameKm(c.getNameKm());
                    dto.setPhone(c.getPhone());
                    dto.setEmail(c.getEmail());
                    dto.setLoyaltyPoints(c.getLoyaltyPoints());
                    dto.setCreditLimit(c.getCreditLimit());
                    dto.setCreditBalance(c.getCreditBalance());
                    return dto;
                })
                .toList();
        response.setCustomers(customers);
        return response;
    }

    @Transactional
    public OfflineSyncDtos.OfflineSaleSyncResponse syncSale(OfflineSyncDtos.OfflineSaleSyncRequest request) {
        return saleService.syncOfflineSale(request);
    }

    private OfflineSyncDtos.OfflineSettingsSnapshot buildSettingsSnapshot(Long storeId) {
        OfflineSyncDtos.OfflineSettingsSnapshot snap = new OfflineSyncDtos.OfflineSettingsSnapshot();
        BusinessSettings biz = businessSettingsRepository.findFirstByOrderByIdAsc().orElse(null);
        SettingsResolver.ReceiptHeader header = settingsResolver.receiptHeader(storeId);
        snap.setBusinessName(header != null ? header.businessName() : (biz != null ? biz.getBusinessName() : "KAKNNEA POS"));
        snap.setBusinessAddress(header != null ? header.address() : (biz != null ? biz.getAddress() : null));
        snap.setBusinessPhone(header != null ? header.phone() : (biz != null ? biz.getPhone() : null));
        snap.setTaxId(header != null ? header.taxIdLine() : null);
        snap.setReceiptFooter(header != null ? header.footer() : (biz != null ? biz.getReceiptFooter() : null));
        snap.setReceiptLogoUrl(biz != null ? biz.getLogoUrl() : null);
        snap.setCurrency(biz != null && biz.getCurrency() != null ? biz.getCurrency() : "USD");
        TaxCalculator.TaxContext taxContext = TaxCalculator.TaxContext.resolve(businessSettingsRepository);
        snap.setTaxMode(taxContext.mode().name());
        snap.setItemTaxModeEnabled(biz != null ? biz.isItemTaxModeEnabled() : true);
        snap.setGlobalTaxModeEnabled(biz != null && biz.isGlobalTaxModeEnabled());
        snap.setGlobalTaxRate(taxContext.globalRate());
        snap.setTaxInclusive(taxContext.inclusive());
        snap.setRequireShiftForSales(settingsResolver.requireShift(storeId));
        snap.setAutoPrintReceipt(biz != null && biz.isAutoPrintReceipt());
        snap.setCashDrawerEnabled(biz != null && biz.isCashDrawerEnabled());
        String cdMode = biz != null && biz.getCashDrawerOpenMode() != null
                ? biz.getCashDrawerOpenMode().trim().toUpperCase(java.util.Locale.ROOT)
                : "ON_PAYMENT";
        snap.setCashDrawerOpenMode("ON_PRINT".equals(cdMode) ? "ON_PRINT" : "ON_PAYMENT");

        BigDecimal khrRate = currencySettingRepository.findAll().stream()
                .filter(c -> "KHR".equalsIgnoreCase(c.getCode()) && c.isActive())
                .map(CurrencySetting::getExchangeRate)
                .findFirst()
                .orElse(new BigDecimal("4100"));
        snap.setExchangeRateKhr(khrRate);
        return snap;
    }

    private static String firstNonBlank(String... values) {
        for (String v : values) {
            if (v != null && !v.isBlank()) {
                return v.trim();
            }
        }
        return "";
    }
}
