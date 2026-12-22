package com.kaknnea.pos.service;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.*;

import com.kaknnea.pos.domain.BusinessSettings;
import com.kaknnea.pos.domain.Category;
import com.kaknnea.pos.domain.CurrencySetting;
import com.kaknnea.pos.domain.Customer;
import com.kaknnea.pos.domain.Payment;
import com.kaknnea.pos.domain.PaymentMethod;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.Sale;
import com.kaknnea.pos.domain.SaleLine;
import com.kaknnea.pos.domain.Shift;
import com.kaknnea.pos.domain.StockItem;
import com.kaknnea.pos.domain.StockMovement;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.dto.OfflineSyncDtos;
import com.kaknnea.pos.dto.ProductDtos;
import com.kaknnea.pos.dto.SaleDtos;
import com.kaknnea.pos.repository.*;
import com.kaknnea.pos.util.SecurityUtil;
import java.math.BigDecimal;
import java.util.List;
import java.util.Optional;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.MockedStatic;
import org.mockito.junit.jupiter.MockitoExtension;
import org.mockito.junit.jupiter.MockitoSettings;
import org.mockito.quality.Strictness;
import org.springframework.data.domain.Sort;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.test.util.ReflectionTestUtils;

@ExtendWith(MockitoExtension.class)
@MockitoSettings(strictness = Strictness.LENIENT)
class OfflineSyncServiceTest {

    @Mock private SaleRepository saleRepository;
    @Mock private ProductRepository productRepository;
    @Mock private StockItemRepository stockItemRepository;
    @Mock private StockMovementRepository stockMovementRepository;
    @Mock private PaymentRepository paymentRepository;
    @Mock private SaleDiscountRepository saleDiscountRepository;
    @Mock private CustomerRepository customerRepository;
    @Mock private CustomerCreditAccountRepository creditAccountRepository;
    @Mock private ShiftRepository shiftRepository;
    @Mock private BusinessSettingsRepository businessSettingsRepository;
    @Mock private TableRepository tableRepository;
    @Mock private PdfService pdfService;
    @Mock private AuditService auditService;
    @Mock private CashEventService cashEventService;
    @Mock private UserRepository userRepository;
    @Mock private StoreRepository storeRepository;
    @Mock private PasswordEncoder passwordEncoder;
    @Mock private PriceListService priceListService;
    @Mock private CreditCollectionService creditCollectionService;
    @Mock private CustomerCreditAllocationRepository creditAllocationRepository;
    @Mock private EmailService emailService;
    @Mock private CurrencySettingRepository currencySettingRepository;
    @Mock private DiningSessionService diningSessionService;
    @Mock private QrOrderBroadcastService broadcastService;
    @Mock private KitchenTicketService kitchenTicketService;
    @Mock private OrderAuditLogService orderAuditLogService;
    @Mock private LoyaltyService loyaltyService;

    @Mock private ProductService productService;
    @Mock private CategoryRepository categoryRepository;
    @Mock private PaymentMethodRepository paymentMethodRepository;
    @Mock private SettingsResolver settingsResolver;
    @Mock private StoreScopeGuard storeScopeGuard;

    private SaleService saleService;
    private OfflineSyncService offlineSyncService;

    @BeforeEach
    void setUp() {
        saleService = new SaleService(saleRepository, productRepository, stockItemRepository,
                stockMovementRepository, paymentRepository, saleDiscountRepository,
                customerRepository, creditAccountRepository, shiftRepository,
                businessSettingsRepository, tableRepository, pdfService, auditService,
                cashEventService, userRepository, storeRepository, passwordEncoder,
                priceListService, creditCollectionService, creditAllocationRepository,
                emailService, currencySettingRepository, diningSessionService, broadcastService,
                kitchenTicketService, orderAuditLogService, loyaltyService);

        offlineSyncService = new OfflineSyncService(
                productService,
                categoryRepository,
                paymentMethodRepository,
                customerRepository,
                businessSettingsRepository,
                currencySettingRepository,
                settingsResolver,
                storeScopeGuard,
                saleService);

        when(saleRepository.saveAndFlush(any(Sale.class))).thenAnswer(inv -> {
            Sale s = inv.getArgument(0);
            if (s.getId() == null) {
                ReflectionTestUtils.setField(s, "id", 701L);
            }
            return s;
        });
        when(saleRepository.save(any(Sale.class))).thenAnswer(inv -> inv.getArgument(0));
        when(paymentRepository.save(any(Payment.class))).thenAnswer(inv -> {
            Payment p = inv.getArgument(0);
            if (p.getId() == null) {
                ReflectionTestUtils.setField(p, "id", 901L);
            }
            return p;
        });
        when(stockItemRepository.save(any(StockItem.class))).thenAnswer(inv -> inv.getArgument(0));
        when(stockMovementRepository.save(any(StockMovement.class))).thenAnswer(inv -> inv.getArgument(0));
    }

    private static <T> T withId(T entity, long id) {
        ReflectionTestUtils.setField(entity, "id", id);
        return entity;
    }

    @Test
    void syncOfflineSale_returnsExistingSaleWithoutDuplicateWrites_whenClientRefMatches() {
        Sale existing = withId(new Sale(), 42L);
        existing.setClientRef("off-uuid-1");
        existing.setOfflineReceiptRef("OFF-T1-20261216-0001");
        existing.setSyncedFromOffline(true);
        existing.setStatus("PAID");
        existing.setGrandTotal(new BigDecimal("5.00"));
        existing.setPaidAmount(new BigDecimal("5.00"));
        when(saleRepository.findByClientRef("off-uuid-1")).thenReturn(Optional.of(existing));

        OfflineSyncDtos.OfflineSaleSyncRequest req = new OfflineSyncDtos.OfflineSaleSyncRequest();
        req.setClientRef("off-uuid-1");

        OfflineSyncDtos.OfflineSaleSyncResponse resp = offlineSyncService.syncSale(req);

        assertTrue(resp.isDeduplicated());
        assertEquals(42L, resp.getSale().getId());
        assertEquals("OFF-T1-20261216-0001", resp.getSale().getOfflineReceiptRef());
        verify(saleRepository, never()).saveAndFlush(any());
        verify(paymentRepository, never()).save(any());
        verify(stockItemRepository, never()).save(any());
    }

    @Test
    void syncOfflineSale_allowsNegativeStockAndProtectsClosedShift_forAlreadyPaidOfflineReceipt() {
        Store store = withId(new Store(), 1L);
        User cashier = withId(new User(), 7L);
        cashier.setEmail("cashier@kaknnea.local");
        cashier.setFullName("Cashier One");

        Shift closedShift = withId(new Shift(), 10L);
        closedShift.setStatus("CLOSED");
        closedShift.setStore(store);

        Shift openShift = withId(new Shift(), 11L);
        openShift.setStatus("OPEN");
        openShift.setOpenedBy(cashier);
        openShift.setStore(store);

        Product coffee = withId(new Product(), 5L);
        coffee.setSku("COF-01");
        coffee.setNameEn("Iced Latte");
        coffee.setPrice(new BigDecimal("2.50"));
        coffee.setTrackInventory(true);
        coffee.setTaxEnabled(false);

        StockItem stock = new StockItem();
        stock.setProduct(coffee);
        stock.setStore(store);
        stock.setQuantity(BigDecimal.ONE);

        when(saleRepository.findByClientRef("off-uuid-2")).thenReturn(Optional.empty());
        when(userRepository.findByEmail("cashier@kaknnea.local")).thenReturn(Optional.of(cashier));
        when(storeRepository.findById(1L)).thenReturn(Optional.of(store));
        when(shiftRepository.findById(10L)).thenReturn(Optional.of(closedShift));
        when(shiftRepository.findByOpenedByIdAndStatus(7L, "OPEN")).thenReturn(List.of(openShift));
        when(shiftRepository.lockStatusById(11L)).thenReturn("OPEN");
        when(productRepository.findById(5L)).thenReturn(Optional.of(coffee));
        when(productRepository.findByIdForUpdate(5L)).thenReturn(Optional.of(coffee));
        when(stockItemRepository.findByProductIdAndStoreIdForUpdate(5L, 1L)).thenReturn(Optional.of(stock));

        SaleDtos.SaleLineRequest lineReq = new SaleDtos.SaleLineRequest();
        lineReq.setProductId(5L);
        lineReq.setQuantity(new BigDecimal("3"));

        SaleDtos.PaymentRequest payReq = new SaleDtos.PaymentRequest();
        payReq.setMethod("CASH");
        payReq.setAmount(new BigDecimal("7.50"));

        OfflineSyncDtos.OfflineSaleSyncRequest req = new OfflineSyncDtos.OfflineSaleSyncRequest();
        req.setClientRef("off-uuid-2");
        req.setOfflineReceiptRef("OFF-POS1-20261216-0002");
        req.setClientCreatedAt("2026-12-16T08:15:00Z");
        req.setStoreId(1L);
        req.setShiftId(10L);
        req.setClientGrandTotal(new BigDecimal("7.50"));
        req.setLines(List.of(lineReq));
        req.setPayments(List.of(payReq));

        try (MockedStatic<SecurityUtil> sec = mockStatic(SecurityUtil.class)) {
            sec.when(SecurityUtil::currentUsername).thenReturn("cashier@kaknnea.local");
            OfflineSyncDtos.OfflineSaleSyncResponse resp = offlineSyncService.syncSale(req);

            assertFalse(resp.isDeduplicated());
            assertEquals("PAID", resp.getSale().getStatus());
            assertEquals(11L, resp.getSale().getShiftId(), "Closed Z-report shift must not be mutated");
            assertTrue(Boolean.TRUE.equals(resp.getSale().getSyncedFromOffline()));
            assertEquals("OFF-POS1-20261216-0002", resp.getSale().getOfflineReceiptRef());
            assertEquals(0, new BigDecimal("-2").compareTo(stock.getQuantity()));
            assertTrue(resp.getWarnings().contains("SHIFT_REATTRIBUTED_FROM:10"));
            assertTrue(resp.getWarnings().stream().anyMatch(w -> w.startsWith("OFFLINE_STOCK_NEGATIVE:COF-01=-2")));
            verify(cashEventService).recordInternal(eq(openShift), eq("SALE_CASH"), eq(new BigDecimal("7.50")), any(), any(), eq(cashier));
        }
    }

    @Test
    void bootstrap_returnsActiveCatalogSettingsMethodsAndCustomersForStore() {
        when(settingsResolver.currentStoreId()).thenReturn(1L);
        when(storeScopeGuard.catalogStore(1L)).thenReturn(1L);

        BusinessSettings biz = new BusinessSettings();
        biz.setBusinessName("MenaLeab Cafe");
        biz.setCurrency("USD");
        biz.setItemTaxModeEnabled(true);
        biz.setTaxInclusive(false);
        biz.setAutoPrintReceipt(true);
        when(businessSettingsRepository.findFirstByOrderByIdAsc()).thenReturn(Optional.of(biz));
        when(settingsResolver.receiptHeader(1L))
                .thenReturn(new SettingsResolver.ReceiptHeader("MenaLeab Cafe", "Phnom Penh", "012345678", null, "Thanks"));
        when(settingsResolver.requireShift(1L)).thenReturn(true);

        CurrencySetting khr = new CurrencySetting();
        khr.setCode("KHR");
        khr.setActive(true);
        khr.setExchangeRate(new BigDecimal("4050"));
        when(currencySettingRepository.findAll()).thenReturn(List.of(khr));

        Category activeCat = withId(new Category(), 2L);
        activeCat.setNameEn("Drinks");
        activeCat.setNameKm("Drinks");
        activeCat.setActive(true);
        when(categoryRepository.findAll(any(Sort.class))).thenReturn(List.of(activeCat));

        ProductDtos.ProductResponse prod = new ProductDtos.ProductResponse();
        prod.setId(5L);
        prod.setNameEn("Latte");
        when(productService.posCatalog(1L)).thenReturn(List.of(prod));

        PaymentMethod cash = withId(new PaymentMethod(), 3L);
        cash.setCode("CASH");
        cash.setName("Cash");
        cash.setCash(true);
        cash.setActive(true);
        when(paymentMethodRepository.findAllByOrderByDisplayOrderAscNameAsc()).thenReturn(List.of(cash));

        Customer cus = withId(new Customer(), 9L);
        cus.setCustomerCode("C001");
        cus.setDisplayName("Walk-in VIP");
        cus.setLoyaltyPoints(120);
        cus.setStatus("ACTIVE");
        when(customerRepository.findAll(any(Sort.class))).thenReturn(List.of(cus));

        OfflineSyncDtos.OfflineBootstrapResponse boot = offlineSyncService.bootstrap(null);

        assertEquals(1L, boot.getStoreId());
        assertEquals("MenaLeab Cafe", boot.getSettings().getBusinessName());
        assertTrue(boot.getSettings().isAutoPrintReceipt());
        assertEquals(0, new BigDecimal("4050").compareTo(boot.getSettings().getExchangeRateKhr()));
        assertEquals(1, boot.getCategories().size());
        assertEquals(1, boot.getProducts().size());
        assertEquals(1, boot.getPaymentMethods().size());
        assertEquals(1, boot.getCustomers().size());
        assertEquals(120, boot.getCustomers().get(0).getLoyaltyPoints());
    }

    @Test
    void syncOfflineSale_reattributesOpenShiftFromDifferentStoreAndFlagsDiscountOverLimit() {
        Store store1 = withId(new Store(), 1L);
        Store store2 = withId(new Store(), 2L);
        User cashier = withId(new User(), 7L);
        cashier.setEmail("cashier@kaknnea.local");

        Shift wrongStoreOpenShift = withId(new Shift(), 20L);
        wrongStoreOpenShift.setStatus("OPEN");
        wrongStoreOpenShift.setStore(store2);

        Shift store1OpenShift = withId(new Shift(), 21L);
        store1OpenShift.setStatus("OPEN");
        store1OpenShift.setStore(store1);
        store1OpenShift.setOpenedBy(cashier);

        Product tea = withId(new Product(), 8L);
        tea.setSku("TEA-08");
        tea.setNameEn("Matcha");
        tea.setPrice(new BigDecimal("10.00"));
        tea.setTrackInventory(false);
        tea.setTaxEnabled(false);

        PolicyGate policyGate = mock(PolicyGate.class);
        when(policyGate.isDiscountOverLimit(any(), any(), any())).thenReturn(true);
        ReflectionTestUtils.setField(saleService, "storeScope", storeScopeGuard);
        ReflectionTestUtils.setField(saleService, "policyGate", policyGate);
        when(storeScopeGuard.storeForNewTicket(1L, "sale")).thenReturn(store1);
        when(saleRepository.findByClientRef("off-uuid-3")).thenReturn(Optional.empty());
        when(userRepository.findByEmail("cashier@kaknnea.local")).thenReturn(Optional.of(cashier));
        when(shiftRepository.findById(20L)).thenReturn(Optional.of(wrongStoreOpenShift));
        when(shiftRepository.findByOpenedByIdAndStatus(7L, "OPEN")).thenReturn(List.of(store1OpenShift));
        when(shiftRepository.lockStatusById(21L)).thenReturn("OPEN");
        when(productRepository.findById(8L)).thenReturn(Optional.of(tea));

        SaleDtos.SaleLineRequest lineReq = new SaleDtos.SaleLineRequest();
        lineReq.setProductId(8L);
        lineReq.setQuantity(BigDecimal.ONE);
        SaleDtos.PaymentRequest payReq = new SaleDtos.PaymentRequest();
        payReq.setMethod("CASH");
        payReq.setAmount(new BigDecimal("6.00"));

        OfflineSyncDtos.OfflineSaleSyncRequest req = new OfflineSyncDtos.OfflineSaleSyncRequest();
        req.setClientRef("off-uuid-3");
        req.setStoreId(1L);
        req.setShiftId(20L);
        req.setInvoiceDiscount(new BigDecimal("4.00"));
        req.setLines(List.of(lineReq));
        req.setPayments(List.of(payReq));

        try (MockedStatic<SecurityUtil> sec = mockStatic(SecurityUtil.class)) {
            sec.when(SecurityUtil::currentUsername).thenReturn("cashier@kaknnea.local");
            OfflineSyncDtos.OfflineSaleSyncResponse resp = offlineSyncService.syncSale(req);

            assertEquals(21L, resp.getSale().getShiftId());
            assertTrue(resp.getWarnings().contains("SHIFT_REATTRIBUTED_FROM:20"));
            assertTrue(resp.getWarnings().contains("OFFLINE_DISCOUNT_OVER_LIMIT:4.00"));
        }

        // Verify over-discounted line total clamps safely at >= 0.
        SaleDtos.SaleLineRequest clampedLine = new SaleDtos.SaleLineRequest();
        clampedLine.setProductId(8L);
        clampedLine.setQuantity(BigDecimal.ONE);
        clampedLine.setLineDiscount(new BigDecimal("15.00"));
        SaleDtos.PaymentRequest clampedPay = new SaleDtos.PaymentRequest();
        clampedPay.setMethod("CASH");
        clampedPay.setAmount(new BigDecimal("1.00"));
        OfflineSyncDtos.OfflineSaleSyncRequest clampedReq = new OfflineSyncDtos.OfflineSaleSyncRequest();
        clampedReq.setClientRef("off-uuid-clamp");
        clampedReq.setStoreId(1L);
        clampedReq.setShiftId(21L);
        clampedReq.setLines(List.of(clampedLine));
        clampedReq.setPayments(List.of(clampedPay));
        when(saleRepository.findByClientRef("off-uuid-clamp")).thenReturn(Optional.empty());
        try (MockedStatic<SecurityUtil> sec = mockStatic(SecurityUtil.class)) {
            sec.when(SecurityUtil::currentUsername).thenReturn("cashier@kaknnea.local");
            OfflineSyncDtos.OfflineSaleSyncResponse clampedResp = offlineSyncService.syncSale(clampedReq);
            assertEquals(0, BigDecimal.ZERO.compareTo(clampedResp.getSale().getGrandTotal()));
        }
    }

    @Test
    void syncOfflineSale_zeroTotalWithDiscount_allowsEmptyPaymentsAndSkipsPaymentInsert() {
        Store store = withId(new Store(), 1L);
        User cashier = withId(new User(), 7L);
        cashier.setEmail("cashier@kaknnea.local");

        Shift openShift = withId(new Shift(), 21L);
        openShift.setStatus("OPEN");
        openShift.setStore(store);

        Product tea = withId(new Product(), 8L);
        tea.setSku("TEA-08");
        tea.setNameEn("Matcha");
        tea.setPrice(new BigDecimal("5.00"));
        tea.setTrackInventory(false);
        tea.setTaxEnabled(false);

        PolicyGate policyGate = mock(PolicyGate.class);
        when(policyGate.isDiscountOverLimit(any(), any(), any())).thenReturn(false);
        ReflectionTestUtils.setField(saleService, "storeScope", storeScopeGuard);
        ReflectionTestUtils.setField(saleService, "policyGate", policyGate);
        when(storeScopeGuard.storeForNewTicket(1L, "sale")).thenReturn(store);
        when(saleRepository.findByClientRef("off-uuid-zero")).thenReturn(Optional.empty());
        when(userRepository.findByEmail("cashier@kaknnea.local")).thenReturn(Optional.of(cashier));
        when(shiftRepository.findById(21L)).thenReturn(Optional.of(openShift));
        when(shiftRepository.lockStatusById(21L)).thenReturn("OPEN");
        when(productRepository.findById(8L)).thenReturn(Optional.of(tea));

        SaleDtos.SaleLineRequest lineReq = new SaleDtos.SaleLineRequest();
        lineReq.setProductId(8L);
        lineReq.setQuantity(BigDecimal.ONE);

        OfflineSyncDtos.OfflineSaleSyncRequest req = new OfflineSyncDtos.OfflineSaleSyncRequest();
        req.setClientRef("off-uuid-zero");
        req.setStoreId(1L);
        req.setShiftId(21L);
        req.setInvoiceDiscount(new BigDecimal("5.00"));
        req.setLines(List.of(lineReq));
        req.setPayments(List.of());

        try (MockedStatic<SecurityUtil> sec = mockStatic(SecurityUtil.class)) {
            sec.when(SecurityUtil::currentUsername).thenReturn("cashier@kaknnea.local");
            OfflineSyncDtos.OfflineSaleSyncResponse resp = offlineSyncService.syncSale(req);

            assertFalse(resp.isDeduplicated());
            assertEquals(0, BigDecimal.ZERO.compareTo(resp.getSale().getGrandTotal()));
            assertEquals(0, BigDecimal.ZERO.compareTo(resp.getSale().getPaidAmount()));
            assertEquals("PAID", resp.getSale().getStatus());
            verify(paymentRepository, never()).save(any(Payment.class));
        }
    }

    @Test
    void syncOfflineSale_recordsOfflineCashierWarningWhenOfflineEmailDiffersFromActor() {
        Store store = withId(new Store(), 1L);
        User owner = withId(new User(), 1L);
        owner.setEmail("owner@kaknnea.local");

        Shift openShift = withId(new Shift(), 21L);
        openShift.setStatus("OPEN");
        openShift.setStore(store);

        Product tea = withId(new Product(), 8L);
        tea.setSku("TEA-08");
        tea.setNameEn("Matcha");
        tea.setPrice(new BigDecimal("4.00"));
        tea.setTrackInventory(false);
        tea.setTaxEnabled(false);

        PolicyGate policyGate = mock(PolicyGate.class);
        when(policyGate.isDiscountOverLimit(any(), any(), any())).thenReturn(false);
        ReflectionTestUtils.setField(saleService, "storeScope", storeScopeGuard);
        ReflectionTestUtils.setField(saleService, "policyGate", policyGate);
        when(storeScopeGuard.storeForNewTicket(1L, "sale")).thenReturn(store);
        when(saleRepository.findByClientRef("off-uuid-cashier")).thenReturn(Optional.empty());
        when(userRepository.findByEmail("owner@kaknnea.local")).thenReturn(Optional.of(owner));
        when(shiftRepository.findById(21L)).thenReturn(Optional.of(openShift));
        when(shiftRepository.lockStatusById(21L)).thenReturn("OPEN");
        when(productRepository.findById(8L)).thenReturn(Optional.of(tea));

        SaleDtos.SaleLineRequest lineReq = new SaleDtos.SaleLineRequest();
        lineReq.setProductId(8L);
        lineReq.setQuantity(BigDecimal.ONE);
        SaleDtos.PaymentRequest payReq = new SaleDtos.PaymentRequest();
        payReq.setMethod("CASH");
        payReq.setAmount(new BigDecimal("4.00"));

        OfflineSyncDtos.OfflineSaleSyncRequest req = new OfflineSyncDtos.OfflineSaleSyncRequest();
        req.setClientRef("off-uuid-cashier");
        req.setStoreId(1L);
        req.setShiftId(21L);
        req.setOfflineCashierEmail("cashier2@kaknnea.local");
        req.setLines(List.of(lineReq));
        req.setPayments(List.of(payReq));

        try (MockedStatic<SecurityUtil> sec = mockStatic(SecurityUtil.class)) {
            sec.when(SecurityUtil::currentUsername).thenReturn("owner@kaknnea.local");
            OfflineSyncDtos.OfflineSaleSyncResponse resp = offlineSyncService.syncSale(req);

            assertTrue(resp.getWarnings().contains("OFFLINE_CASHIER:cashier2@kaknnea.local"));
            assertNotNull(resp.getSale().getInvoiceNumber());
        }
    }

    @Test
    void syncOfflineSale_flagsPriceDiffWhenManagerDrainsCashierSaleAndRejectsUnderpaid() {
        Store store = withId(new Store(), 1L);
        User owner = withId(new User(), 1L);
        owner.setEmail("owner@kaknnea.local");

        Shift openShift = withId(new Shift(), 21L);
        openShift.setStatus("OPEN");
        openShift.setStore(store);

        Product coffee = withId(new Product(), 8L);
        coffee.setSku("COF-08");
        coffee.setNameEn("Latte");
        coffee.setPrice(new BigDecimal("7.00"));
        coffee.setTrackInventory(false);
        coffee.setTaxEnabled(false);

        PolicyGate policyGate = mock(PolicyGate.class);
        when(policyGate.isDiscountOverLimit(any(), any(), any())).thenReturn(false);
        ReflectionTestUtils.setField(saleService, "storeScope", storeScopeGuard);
        ReflectionTestUtils.setField(saleService, "policyGate", policyGate);
        when(storeScopeGuard.storeForNewTicket(1L, "sale")).thenReturn(store);
        when(saleRepository.findByClientRef("off-uuid-diff")).thenReturn(Optional.empty());
        when(saleRepository.findByClientRef("off-uuid-underpaid")).thenReturn(Optional.empty());
        when(userRepository.findByEmail("owner@kaknnea.local")).thenReturn(Optional.of(owner));
        when(shiftRepository.findById(21L)).thenReturn(Optional.of(openShift));
        when(shiftRepository.lockStatusById(21L)).thenReturn("OPEN");
        when(productRepository.findById(8L)).thenReturn(Optional.of(coffee));

        SaleDtos.SaleLineRequest lineReq = new SaleDtos.SaleLineRequest();
        lineReq.setProductId(8L);
        lineReq.setQuantity(BigDecimal.ONE);
        lineReq.setUnitPrice(new BigDecimal("5.00"));

        SaleDtos.PaymentRequest payReq = new SaleDtos.PaymentRequest();
        payReq.setMethod("CASH");
        payReq.setAmount(new BigDecimal("5.00"));

        OfflineSyncDtos.OfflineSaleSyncRequest req = new OfflineSyncDtos.OfflineSaleSyncRequest();
        req.setClientRef("off-uuid-diff");
        req.setStoreId(1L);
        req.setShiftId(21L);
        req.setOfflineCashierEmail("cashier2@kaknnea.local");
        req.setClientGrandTotal(new BigDecimal("5.00"));
        req.setLines(List.of(lineReq));
        req.setPayments(List.of(payReq));

        try (MockedStatic<SecurityUtil> sec = mockStatic(SecurityUtil.class)) {
            sec.when(SecurityUtil::currentUsername).thenReturn("owner@kaknnea.local");
            OfflineSyncDtos.OfflineSaleSyncResponse resp = offlineSyncService.syncSale(req);

            assertTrue(resp.getWarnings().contains("OFFLINE_PRICE_DIFF:COF-08"));
            assertTrue(resp.getWarnings().contains("OFFLINE_CASHIER:cashier2@kaknnea.local"));
            assertEquals(0, new BigDecimal("5.00").compareTo(resp.getSale().getGrandTotal()));
            assertEquals(0, new BigDecimal("5.00").compareTo(resp.getSale().getPaidAmount()));
        }

        SaleDtos.SaleLineRequest underLine = new SaleDtos.SaleLineRequest();
        underLine.setProductId(8L);
        underLine.setQuantity(BigDecimal.ONE);
        SaleDtos.PaymentRequest shortPay = new SaleDtos.PaymentRequest();
        shortPay.setMethod("CASH");
        shortPay.setAmount(new BigDecimal("4.00"));

        OfflineSyncDtos.OfflineSaleSyncRequest underReq = new OfflineSyncDtos.OfflineSaleSyncRequest();
        underReq.setClientRef("off-uuid-underpaid");
        underReq.setStoreId(1L);
        underReq.setShiftId(21L);
        underReq.setLines(List.of(underLine));
        underReq.setPayments(List.of(shortPay));

        try (MockedStatic<SecurityUtil> sec = mockStatic(SecurityUtil.class)) {
            sec.when(SecurityUtil::currentUsername).thenReturn("owner@kaknnea.local");
            assertThrows(com.kaknnea.pos.exception.ApiException.class,
                    () -> offlineSyncService.syncSale(underReq));
        }
    }

    @Test
    void createSale_withClientUnitPriceIncludingModifiers_doesNotDoubleAddModifierDelta() {
        Store store = withId(new Store(), 1L);
        User cashier = withId(new User(), 7L);
        cashier.setEmail("cashier@kaknnea.local");

        Shift openShift = withId(new Shift(), 21L);
        openShift.setStatus("OPEN");
        openShift.setStore(store);

        Product coffee = withId(new Product(), 5L);
        coffee.setNameEn("Latte");
        coffee.setPrice(new BigDecimal("3.00"));
        coffee.setTrackInventory(false);
        coffee.setTaxEnabled(false);

        com.kaknnea.pos.domain.ModifierGroup sizeGroup = new com.kaknnea.pos.domain.ModifierGroup();
        sizeGroup.setId(1L);
        sizeGroup.setNameEn("Size");
        sizeGroup.setActive(true);
        com.kaknnea.pos.domain.ModifierOption largeOption = new com.kaknnea.pos.domain.ModifierOption();
        largeOption.setId(2L);
        largeOption.setNameEn("Large");
        largeOption.setPriceDelta(new BigDecimal("0.50"));
        largeOption.setActive(true);
        sizeGroup.setOptions(List.of(largeOption));
        coffee.setModifierGroups(List.of(sizeGroup));

        PolicyGate policyGate = mock(PolicyGate.class);
        SecurityPolicyService securityPolicy = mock(SecurityPolicyService.class);
        ReflectionTestUtils.setField(saleService, "policyGate", policyGate);
        ReflectionTestUtils.setField(saleService, "securityPolicy", securityPolicy);
        ReflectionTestUtils.setField(saleService, "storeScope", storeScopeGuard);

        when(userRepository.findByEmail("cashier@kaknnea.local")).thenReturn(Optional.of(cashier));
        when(loyaltyService.applyReward(any(), any())).thenReturn(BigDecimal.ZERO);
        when(storeScopeGuard.storeForNewTicket(1L, "sale")).thenReturn(store);
        when(shiftRepository.findByOpenedByIdAndStatus(7L, "OPEN")).thenReturn(List.of(openShift));
        when(productRepository.findById(5L)).thenReturn(Optional.of(coffee));
        when(saleRepository.save(any(Sale.class))).thenAnswer(inv -> {
            Sale s = inv.getArgument(0);
            if (s.getId() == null) {
                ReflectionTestUtils.setField(s, "id", 888L);
            }
            return s;
        });

        SaleDtos.SaleLineRequest lineReq = new SaleDtos.SaleLineRequest();
        lineReq.setProductId(5L);
        lineReq.setQuantity(BigDecimal.ONE);
        lineReq.setUnitPrice(new BigDecimal("3.50")); // product.price (3.00) + modifier (+0.50)
        lineReq.setModifierData("[{\"groupId\":1,\"groupName\":\"Size\",\"optionId\":2,\"optionName\":\"Large\",\"priceDelta\":0.50}]");

        SaleDtos.SaleCreateRequest createReq = new SaleDtos.SaleCreateRequest();
        createReq.setStoreId(1L);
        createReq.setLines(List.of(lineReq));

        try (MockedStatic<SecurityUtil> sec = mockStatic(SecurityUtil.class)) {
            sec.when(SecurityUtil::currentUsername).thenReturn("cashier@kaknnea.local");
            SaleDtos.SaleResponse resp = saleService.create(createReq);

            assertEquals(0, new BigDecimal("3.50").compareTo(resp.getGrandTotal()));
            verify(policyGate, never()).require(
                    eq(PolicyGate.Rule.PRICE_OVERRIDE), any(), any(), any(), any(), any(), any());
        }

        // Tampered negative client priceDelta must be ignored; DB option delta (+0.50) governs catalog (3.50)
        // so sending unitPrice=1.00 triggers PRICE_OVERRIDE approval.
        SaleDtos.SaleLineRequest tamperedLine = new SaleDtos.SaleLineRequest();
        tamperedLine.setProductId(5L);
        tamperedLine.setQuantity(BigDecimal.ONE);
        tamperedLine.setUnitPrice(new BigDecimal("1.00"));
        tamperedLine.setModifierData("[{\"groupId\":1,\"groupName\":\"Size\",\"optionId\":2,\"optionName\":\"Large\",\"priceDelta\":-2.00}]");
        SaleDtos.SaleCreateRequest tamperedReq = new SaleDtos.SaleCreateRequest();
        tamperedReq.setStoreId(1L);
        tamperedReq.setLines(List.of(tamperedLine));

        try (MockedStatic<SecurityUtil> sec = mockStatic(SecurityUtil.class)) {
            sec.when(SecurityUtil::currentUsername).thenReturn("cashier@kaknnea.local");
            saleService.create(tamperedReq);

            verify(policyGate).require(
                    eq(PolicyGate.Rule.PRICE_OVERRIDE), any(), any(), eq(new BigDecimal("2.50")), any(), any(), any());
        }
    }

    @Test
    void syncOfflineSale_settlesOrphanedDraftCreatedBeforeTimeout_intoPaidSale() {
        Store store = withId(new Store(), 1L);
        User cashier = withId(new User(), 7L);
        cashier.setEmail("cashier@kaknnea.local");
        cashier.setFullName("Cashier One");

        Shift openShift = withId(new Shift(), 11L);
        openShift.setStatus("OPEN");
        openShift.setOpenedBy(cashier);
        openShift.setStore(store);

        Product coffee = withId(new Product(), 5L);
        coffee.setSku("COF-01");
        coffee.setNameEn("Iced Latte");
        coffee.setPrice(new BigDecimal("2.50"));
        coffee.setTrackInventory(true);
        coffee.setTaxEnabled(false);

        StockItem stock = new StockItem();
        stock.setProduct(coffee);
        stock.setStore(store);
        stock.setQuantity(new BigDecimal("5"));

        SaleLine oldDraftLine = new SaleLine();
        oldDraftLine.setProduct(coffee);
        oldDraftLine.setQuantity(BigDecimal.ONE);
        oldDraftLine.setUnitPrice(new BigDecimal("2.50"));
        oldDraftLine.setLineTotal(new BigDecimal("2.50"));

        Sale orphanedDraft = withId(new Sale(), 777L);
        orphanedDraft.setClientRef("off-timeout-1");
        orphanedDraft.setStatus("DRAFT");
        orphanedDraft.setSyncedFromOffline(false);
        orphanedDraft.setStore(store);
        orphanedDraft.getLines().add(oldDraftLine);

        when(saleRepository.findByClientRef("off-timeout-1")).thenReturn(Optional.of(orphanedDraft));
        when(userRepository.findByEmail("cashier@kaknnea.local")).thenReturn(Optional.of(cashier));
        when(storeRepository.findById(1L)).thenReturn(Optional.of(store));
        when(shiftRepository.findById(11L)).thenReturn(Optional.of(openShift));
        when(shiftRepository.lockStatusById(11L)).thenReturn("OPEN");
        when(productRepository.findById(5L)).thenReturn(Optional.of(coffee));
        when(productRepository.findByIdForUpdate(5L)).thenReturn(Optional.of(coffee));
        when(stockItemRepository.findByProductIdAndStoreIdForUpdate(5L, 1L)).thenReturn(Optional.of(stock));

        SaleDtos.SaleLineRequest lineReq = new SaleDtos.SaleLineRequest();
        lineReq.setProductId(5L);
        lineReq.setQuantity(new BigDecimal("2"));

        SaleDtos.PaymentRequest payReq = new SaleDtos.PaymentRequest();
        payReq.setMethod("CASH");
        payReq.setAmount(new BigDecimal("5.00"));

        OfflineSyncDtos.OfflineSaleSyncRequest req = new OfflineSyncDtos.OfflineSaleSyncRequest();
        req.setClientRef("off-timeout-1");
        req.setOfflineReceiptRef("OFF-POS1-20261217-0001");
        req.setClientCreatedAt("2026-12-17T06:00:00Z");
        req.setStoreId(1L);
        req.setShiftId(11L);
        req.setClientGrandTotal(new BigDecimal("5.00"));
        req.setLines(List.of(lineReq));
        req.setPayments(List.of(payReq));

        try (MockedStatic<SecurityUtil> sec = mockStatic(SecurityUtil.class)) {
            sec.when(SecurityUtil::currentUsername).thenReturn("cashier@kaknnea.local");
            OfflineSyncDtos.OfflineSaleSyncResponse resp = offlineSyncService.syncSale(req);

            assertFalse(resp.isDeduplicated());
            assertEquals(777L, resp.getSale().getId());
            assertEquals("PAID", resp.getSale().getStatus());
            assertTrue(Boolean.TRUE.equals(resp.getSale().getSyncedFromOffline()));
            assertEquals(0, new BigDecimal("5.00").compareTo(resp.getSale().getPaidAmount()));
            assertEquals(0, new BigDecimal("3").compareTo(stock.getQuantity()));
            verify(paymentRepository, atLeastOnce()).save(any(Payment.class));
            verify(cashEventService).recordInternal(
                    eq(openShift), eq("SALE_CASH"), eq(new BigDecimal("5.00")), any(), eq(orphanedDraft), eq(cashier));
        }
    }

    @Test
    void syncOfflineSale_throwsConflictWhenClientRefBelongsToVoidSale() {
        Sale voided = withId(new Sale(), 99L);
        voided.setClientRef("off-void-1");
        voided.setStatus("VOID");
        when(saleRepository.findByClientRef("off-void-1")).thenReturn(Optional.of(voided));

        OfflineSyncDtos.OfflineSaleSyncRequest req = new OfflineSyncDtos.OfflineSaleSyncRequest();
        req.setClientRef("off-void-1");

        assertThrows(com.kaknnea.pos.exception.ApiException.class,
                () -> offlineSyncService.syncSale(req));
    }
}
