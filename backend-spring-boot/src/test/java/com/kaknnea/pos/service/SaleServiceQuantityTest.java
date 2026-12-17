package com.kaknnea.pos.service;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertSame;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyLong;
import static org.mockito.Mockito.lenient;
import static org.mockito.Mockito.mockStatic;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;

import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.ProductBundleComponent;
import com.kaknnea.pos.domain.Sale;
import com.kaknnea.pos.domain.SaleLine;
import com.kaknnea.pos.domain.Shift;
import com.kaknnea.pos.domain.StockItem;
import com.kaknnea.pos.domain.StockMovement;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.Unit;
import com.kaknnea.pos.dto.SaleDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.*;
import com.kaknnea.pos.util.SecurityUtil;
import java.math.BigDecimal;
import java.util.ArrayList;
import java.util.List;
import java.util.NoSuchElementException;
import java.util.Optional;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.NullSource;
import org.junit.jupiter.params.provider.ValueSource;
import org.mockito.ArgumentCaptor;
import org.mockito.Mock;
import org.mockito.MockedStatic;
import org.mockito.junit.jupiter.MockitoExtension;
import org.mockito.junit.jupiter.MockitoSettings;
import org.mockito.quality.Strictness;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.test.util.ReflectionTestUtils;

/**
 * Database-free: sale-line quantity validation and the exact sale-unit to stock-unit conversion in {@link SaleService},
 * driven through the real service over mocked repositories (the same seams {@code StockWriterLockOrderTest} uses). No
 * Spring context, no MySQL.
 *
 * <p>What this proves: the validation and conversion decisions, what is passed to the stock row and the movement, and
 * that a refused operation calls no write method on the mocks. What it CANNOT prove: that the database rolls back, or what
 * the {@code DECIMAL(18,2)} quantity columns do with a 3- to 6-decimal value. Both need a disposable database.
 */
@ExtendWith(MockitoExtension.class)
@MockitoSettings(strictness = Strictness.LENIENT)
class SaleServiceQuantityTest {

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

    private SaleService service;
    private Store store;

    @BeforeEach
    void setUp() {
        service = new SaleService(saleRepository, productRepository, stockItemRepository,
                stockMovementRepository, paymentRepository, saleDiscountRepository,
                customerRepository, creditAccountRepository, shiftRepository,
                businessSettingsRepository, tableRepository, pdfService, auditService,
                cashEventService, userRepository, storeRepository, passwordEncoder,
                priceListService, creditCollectionService, creditAllocationRepository,
                emailService, currencySettingRepository, diningSessionService, broadcastService,
                kitchenTicketService, orderAuditLogService, loyaltyService);
        store = withId(new Store(), 1L);
        store.setName("Main");
        lenient().when(stockItemRepository.save(any(StockItem.class))).thenAnswer(inv -> inv.getArgument(0));
        lenient().when(stockMovementRepository.save(any(StockMovement.class))).thenAnswer(inv -> inv.getArgument(0));
    }

    // ── fixtures ────────────────────────────────────────────────────────

    private static <T> T withId(T entity, long id) {
        ReflectionTestUtils.setField(entity, "id", id);
        return entity;
    }

    private static BigDecimal d(String v) {
        return new BigDecimal(v);
    }

    private static void assertValue(String expected, BigDecimal actual) {
        assertEquals(0, d(expected).compareTo(actual), "expected " + expected + " but was " + actual.toPlainString());
    }

    private static Unit unit(long id, String code, String group, String factor) {
        Unit u = withId(new Unit(), id);
        u.setCode(code);
        u.setBaseUnitGroup(group);
        u.setConversionFactor(d(factor));
        return u;
    }

    private static final Unit KG = unit(1, "KG", "MASS", "1");
    private static final Unit G = unit(2, "G", "MASS", "0.001");
    /** A deliberately awkward unit: 1 THIRD = 3 KG, so KG to THIRD (1 / 3) does not terminate. */
    private static final Unit THIRD = unit(3, "THIRD", "MASS", "3");
    /** Finer than the stock scale allows: 0.001 of these is 0.0000001 KG, seven decimals. */
    private static final Unit TENTH_MILLIGRAM = unit(4, "TMG", "MASS", "0.0001");

    private Product product(long id, boolean tracked, Unit saleUnit, Unit stockUnit) {
        Product p = withId(new Product(), id);
        p.setNameEn("Flour " + id);
        p.setTrackInventory(tracked);
        p.setSaleUnit(saleUnit);
        p.setStockUnit(stockUnit);
        lenient().when(productRepository.findByIdForUpdate(id)).thenReturn(Optional.of(p));
        return p;
    }

    private StockItem stockRow(Product product, String quantity) {
        StockItem item = new StockItem();
        item.setProduct(product);
        item.setStore(store);
        item.setQuantity(d(quantity));
        lenient().when(stockItemRepository.findByProductIdAndStoreIdForUpdate(product.getId(), 1L))
                .thenReturn(Optional.of(item));
        return item;
    }

    private SaleLine saleLine(long id, Product product, String quantity) {
        SaleLine l = withId(new SaleLine(), id);
        l.setProduct(product);
        l.setQuantity(d(quantity));
        l.setStockDeductedQuantity(BigDecimal.ZERO);
        l.setRefundedQuantity(BigDecimal.ZERO);
        return l;
    }

    private Sale sale(SaleLine... lines) {
        Shift shift = new Shift();
        shift.setStore(store);
        Sale s = withId(new Sale(), 10L);
        s.setShift(shift);
        s.setLines(new ArrayList<>());
        for (SaleLine l : lines) {
            l.setSale(s);
            s.getLines().add(l);
        }
        return s;
    }

    private static SaleDtos.SaleCreateRequest request(String... quantities) {
        SaleDtos.SaleCreateRequest r = new SaleDtos.SaleCreateRequest();
        List<SaleDtos.SaleLineRequest> lines = new ArrayList<>();
        for (String q : quantities) {
            SaleDtos.SaleLineRequest l = new SaleDtos.SaleLineRequest();
            l.setProductId(5L);
            l.setQuantity(q == null ? null : d(q));
            lines.add(l);
        }
        r.setLines(lines);
        return r;
    }

    private void verifyNothingTouched() {
        verifyNoInteractions(saleRepository, productRepository, stockItemRepository, stockMovementRepository,
                paymentRepository, saleDiscountRepository, customerRepository, creditAccountRepository, shiftRepository,
                businessSettingsRepository, tableRepository, userRepository, storeRepository, priceListService,
                diningSessionService, loyaltyService, auditService, orderAuditLogService);
    }

    private BigDecimal exact(Product product, String saleQuantity) {
        return ReflectionTestUtils.invokeMethod(service, "toExactStockUnitQuantity", product, d(saleQuantity));
    }

    // ── line quantity validation: create / estimate / update ────────────

    @ParameterizedTest
    @NullSource
    @ValueSource(strings = {"0", "0.000", "-1", "-0.001", "0.0001", "0.3751", "1.2345", "0.0005"})
    void create_rejectsAnInvalidQuantity_beforeTouchingAnything(String quantity) {
        assertThrows(ApiException.class, () -> service.create(request(quantity)));
        verifyNothingTouched();
    }

    @ParameterizedTest
    @NullSource
    @ValueSource(strings = {"0", "-1", "0.0001", "0.3751"})
    void createEstimate_rejectsAnInvalidQuantity_beforeTouchingAnything(String quantity) {
        assertThrows(ApiException.class, () -> service.createEstimate(request(quantity)));
        verifyNothingTouched();
    }

    @Test
    void create_namesTheOffendingLine_andTheRuleItBroke() {
        ApiException e = assertThrows(ApiException.class, () -> service.create(request("1", "0.3751")));
        assertTrue(e.getMessage().contains("Line 2 quantity"), e.getMessage());
        assertTrue(e.getMessage().contains("at most 3 decimal places"), e.getMessage());
        verifyNothingTouched();
    }

    @Test
    void create_aRejectedLaterLine_meansNoEarlierLineWasTouched() {
        assertThrows(ApiException.class, () -> service.create(request("1", "2", "0")));
        verifyNothingTouched();
    }

    @Test
    void update_rejectsAnInvalidQuantity_andTheLoadedSaleIsNotChanged() {
        SaleLine existing = saleLine(1L, product(5L, false, KG, KG), "2");
        Sale sale = sale(existing);
        sale.setStatus("DRAFT");
        sale.setPaidAmount(BigDecimal.ZERO);
        sale.setDisplayName("Original");
        when(saleRepository.findByIdForUpdate(10L)).thenReturn(Optional.of(sale)); // update() takes the locked read
        SaleDtos.SaleCreateRequest req = request("0.3751");
        req.setDisplayName("Changed");

        assertThrows(ApiException.class, () -> service.update(10L, req));

        assertEquals(1, sale.getLines().size());
        assertSame(existing, sale.getLines().get(0));
        assertEquals("Original", sale.getDisplayName(), "nothing on the loaded sale may change before the check");
        verify(saleRepository, never()).save(any());
        verifyNoInteractions(customerRepository, productRepository, stockItemRepository, stockMovementRepository);
    }

    @ParameterizedTest
    @ValueSource(strings = {"1", "2", "0.375", "1.250", "0.001", "999999.999", "1000000.000"})
    void create_aValidQuantity_passesValidation_andTheFlowCarriesOn(String quantity) {
        // Past the check the next step looks the signed-in user up; an empty lookup ends the call with a different
        // exception from the validation's ApiException, which is how this shows the quantity was accepted.
        when(userRepository.findByEmail("tester")).thenReturn(Optional.empty());
        try (MockedStatic<SecurityUtil> sec = mockStatic(SecurityUtil.class)) {
            sec.when(SecurityUtil::currentUsername).thenReturn("tester");
            assertThrows(NoSuchElementException.class, () -> service.create(request(quantity)));
        }
        verify(userRepository).findByEmail("tester");
    }

    @Test
    void createEstimate_aFractionalQuantity_passesValidation_andTheFlowCarriesOn() {
        when(userRepository.findByEmail("tester")).thenReturn(Optional.empty());
        try (MockedStatic<SecurityUtil> sec = mockStatic(SecurityUtil.class)) {
            sec.when(SecurityUtil::currentUsername).thenReturn("tester");
            assertThrows(NoSuchElementException.class, () -> service.createEstimate(request("0.375")));
        }
    }

    // ── exact conversion ────────────────────────────────────────────────

    @Test
    void threeGramsSoldFromKilogramStock_isExactlyThreeThousandthsOfAKilogram() {
        BigDecimal stockQty = exact(product(5L, true, G, KG), "3");
        assertEquals(0, d("0.003").compareTo(stockQty));
        assertTrue(stockQty.scale() <= 6);
    }

    @Test
    void aFractionalSaleQuantity_convertsExactly() {
        assertValue("0.000375", exact(product(5L, true, G, KG), "0.375"));
        assertValue("375", exact(product(6L, true, KG, G), "0.375")); // 0.375 KG into gram stock
    }

    @Test
    void aResultBeyondThreeDecimals_isKeptNotRounded_whileTheLegacyConversionRoundedIt() {
        Product p = product(5L, true, G, KG);
        assertValue("0.0005", exact(p, "0.5")); // 0.5 g = 0.0005 kg
        BigDecimal legacy = ReflectionTestUtils.invokeMethod(service, "toStockUnitQuantity", p, d("0.5"));
        assertValue("0.001", legacy); // pins WHY the sale path no longer uses it
    }

    @Test
    void anInexactConversion_isRejected_notApproximated() {
        Product p = product(5L, true, KG, THIRD); // 1 KG into stock counted in units of 3 KG: 1/3
        ApiException e = assertThrows(ApiException.class, () -> exact(p, "1"));
        assertTrue(e.getMessage().contains("cannot be converted exactly"), e.getMessage());
        assertTrue(e.getMessage().contains("Flour 5"), e.getMessage());
    }

    @Test
    void aStockQuantityBeyondSixDecimals_isRejected_notRounded() {
        Product p = product(5L, true, TENTH_MILLIGRAM, KG); // 0.001 x 0.0001 = 0.0000001 kg
        ApiException e = assertThrows(ApiException.class, () -> exact(p, "0.001"));
        assertTrue(e.getMessage().contains("cannot be stored exactly"), e.getMessage());
    }

    @Test
    void whenNoUnitConversionApplies_theQuantityIsReturnedAsItIs() {
        assertValue("0.375", exact(product(5L, true, KG, KG), "0.375"));          // same unit
        assertValue("3", exact(product(6L, false, G, KG), "3"));                  // not tracked
        assertValue("3", exact(product(7L, true, null, KG), "3"));                // no sale unit configured
        assertValue("3", exact(product(8L, true, G, unit(9, "L", "VOLUME", "1")), "3")); // different base group
    }

    // ── deduction: stock row and movement carry the same exact quantity ─

    @Test
    void deduction_ofThreeGrams_takesZeroPointZeroZeroThreeKg_fromTheRow_andRecordsTheSameInTheMovement() {
        Product flour = product(5L, true, G, KG);
        StockItem row = stockRow(flour, "10");
        SaleLine line = saleLine(1L, flour, "3");
        Sale sale = sale(line);

        ReflectionTestUtils.invokeMethod(service, "applyStockForSale", sale);

        assertValue("9.997", row.getQuantity());
        ArgumentCaptor<StockMovement> movement = ArgumentCaptor.forClass(StockMovement.class);
        verify(stockMovementRepository).save(movement.capture());
        assertValue("-0.003", movement.getValue().getQuantity());
        assertValue("3", line.getStockDeductedQuantity()); // tracked in SALE units, as before
    }

    @Test
    void deduction_ofAFractionalQuantity_keepsEveryDigit() {
        Product flour = product(5L, true, G, KG);
        StockItem row = stockRow(flour, "10");
        Sale sale = sale(saleLine(1L, flour, "0.375"));

        ReflectionTestUtils.invokeMethod(service, "applyStockForSale", sale);

        ArgumentCaptor<StockMovement> movement = ArgumentCaptor.forClass(StockMovement.class);
        verify(stockMovementRepository).save(movement.capture());
        assertValue("-0.000375", movement.getValue().getQuantity());
        assertValue("9.999625", row.getQuantity());
    }

    @Test
    void deduction_oneLineOfManyThatCannotBeConverted_refusesTheWholeSale_beforeAnyLineMoves() {
        Product good = product(5L, true, G, KG);
        Product bad = product(6L, true, KG, THIRD);
        StockItem goodRow = stockRow(good, "10");
        StockItem badRow = stockRow(bad, "10");
        SaleLine first = saleLine(1L, good, "3");     // would convert fine
        SaleLine second = saleLine(2L, bad, "1");     // 1/3: cannot
        Sale sale = sale(first, second);

        assertThrows(ApiException.class, () -> ReflectionTestUtils.invokeMethod(service, "applyStockForSale", sale));

        assertValue("10", goodRow.getQuantity());
        assertValue("10", badRow.getQuantity());
        verify(stockItemRepository, never()).save(any());
        verify(stockMovementRepository, never()).save(any());
        assertValue("0", first.getStockDeductedQuantity());
        assertValue("0", second.getStockDeductedQuantity());
        assertNull(first.getCostPriceAtSale(), "no cost snapshot may be taken for a refused sale");
        // the rows were locked before the conversion was judged
        verify(productRepository).findByIdForUpdate(5L);
        verify(stockItemRepository).findByProductIdAndStoreIdForUpdate(5L, 1L);
    }

    @Test
    void deduction_whenTheExactQuantityExceedsStock_isRefusedWithTheRowUntouched() {
        Product flour = product(5L, true, G, KG);
        StockItem row = stockRow(flour, "0.002");
        Sale sale = sale(saleLine(1L, flour, "3")); // needs 0.003 kg

        assertThrows(ApiException.class, () -> ReflectionTestUtils.invokeMethod(service, "applyStockForSale", sale));

        assertValue("0.002", row.getQuantity());
        verify(stockItemRepository, never()).save(any());
        verify(stockMovementRepository, never()).save(any());
    }

    @Test
    void deduction_ofAnAssembledBundle_convertsEachComponentExactly() {
        Product flour = product(5L, true, G, KG);
        StockItem row = stockRow(flour, "10");
        Product bundle = product(7L, false, KG, KG);
        bundle.setProductType("BUNDLE");
        bundle.setBundleMode("ASSEMBLED_ON_SALE");
        ProductBundleComponent component = new ProductBundleComponent();
        component.setBundleProduct(bundle);
        component.setComponentProduct(flour);
        component.setComponentQuantity(d("12.5")); // 12.5 g of flour per bundle
        bundle.setBundleComponents(new ArrayList<>(List.of(component)));
        Sale sale = sale(saleLine(1L, bundle, "0.5")); // half a bundle: 6.25 g = 0.00625 kg

        ReflectionTestUtils.invokeMethod(service, "applyStockForSale", sale);

        ArgumentCaptor<StockMovement> movement = ArgumentCaptor.forClass(StockMovement.class);
        verify(stockMovementRepository).save(movement.capture());
        assertValue("-0.00625", movement.getValue().getQuantity());
        assertValue("9.99375", row.getQuantity());
    }

    // ── stock check uses the same exact quantity ────────────────────────

    @Test
    void stockCheck_acceptsExactlyEnoughStock_thatTheLegacyRoundingWouldHaveRefused() {
        Product flour = product(5L, true, G, KG);
        stockRow(flour, "0.0005");
        Sale sale = sale(saleLine(1L, flour, "0.5")); // exactly 0.0005 kg; legacy asked for 0.001

        ReflectionTestUtils.invokeMethod(service, "validateSaleStockAvailable", sale, true, (Shift) null);
    }

    @Test
    void stockCheck_refusesWhenTheExactQuantityIsOneUnitOfScaleShort() {
        Product flour = product(5L, true, G, KG);
        stockRow(flour, "0.000499");
        Sale sale = sale(saleLine(1L, flour, "0.5"));

        assertThrows(ApiException.class, () -> ReflectionTestUtils
                .invokeMethod(service, "validateSaleStockAvailable", sale, true, (Shift) null));
    }

    @Test
    void stockCheck_refusesAnInexactConversion_afterTakingTheLocksAndBeforeReadingTheDecision() {
        Product bad = product(6L, true, KG, THIRD);
        stockRow(bad, "10");
        Sale sale = sale(saleLine(1L, bad, "1"));

        assertThrows(ApiException.class, () -> ReflectionTestUtils
                .invokeMethod(service, "validateSaleStockAvailable", sale, true, (Shift) null));

        verify(stockItemRepository).findByProductIdAndStoreIdForUpdate(6L, 1L);
        verify(stockItemRepository, never()).save(any());
        verify(stockMovementRepository, never()).save(any());
    }

    @Test
    void anUntrackedProduct_isNeverConverted_orLocked() {
        Product service1 = product(5L, false, TENTH_MILLIGRAM, KG); // would be inexact if it were tracked
        Sale sale = sale(saleLine(1L, service1, "0.001"));

        ReflectionTestUtils.invokeMethod(service, "validateSaleStockAvailable", sale, true, (Shift) null);
        ReflectionTestUtils.invokeMethod(service, "applyStockForSale", sale);

        verify(stockItemRepository, never()).findByProductIdAndStoreIdForUpdate(anyLong(), anyLong());
        verify(stockMovementRepository, never()).save(any());
    }
}
