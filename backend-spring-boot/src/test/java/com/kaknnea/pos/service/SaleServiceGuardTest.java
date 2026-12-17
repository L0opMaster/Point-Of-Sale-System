package com.kaknnea.pos.service;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertSame;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.ArgumentMatchers.anyCollection;
import static org.mockito.Mockito.mockStatic;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;

import com.kaknnea.pos.domain.Customer;
import com.kaknnea.pos.domain.Payment;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.Register;
import com.kaknnea.pos.domain.Sale;
import com.kaknnea.pos.domain.SaleLine;
import com.kaknnea.pos.domain.Shift;
import com.kaknnea.pos.domain.StockItem;
import com.kaknnea.pos.domain.StockMovement;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.dto.SaleDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.*;
import com.kaknnea.pos.util.SecurityUtil;
import java.math.BigDecimal;
import java.util.ArrayList;
import java.util.List;
import java.util.Optional;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;
import org.mockito.Mock;
import org.mockito.MockedStatic;
import org.mockito.junit.jupiter.MockitoExtension;
import org.mockito.junit.jupiter.MockitoSettings;
import org.mockito.quality.Strictness;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.test.util.ReflectionTestUtils;

/**
 * Database-free: the Phase 2B-3b.64B guards in {@link SaleService} - refunded sales cannot take a payment or become
 * credit, and a sale whose lines have stock or delivery history cannot be voided, deleted or rebuilt. Mocked
 * repositories only, so "no side effects" means "no write method of any repository, no loyalty, cash or audit call".
 * Whether the database rolls back, and how two real transactions behave, are NOT covered here.
 */
@ExtendWith(MockitoExtension.class)
@MockitoSettings(strictness = Strictness.LENIENT)
class SaleServiceGuardTest {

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
    }

    // ── fixtures ────────────────────────────────────────────────────────

    private static <T> T withId(T entity, long id) {
        ReflectionTestUtils.setField(entity, "id", id);
        return entity;
    }

    private static SaleLine line(long id, String quantity) {
        Product product = withId(new Product(), 5L);
        product.setNameEn("Flour");
        SaleLine l = withId(new SaleLine(), id);
        l.setProduct(product);
        l.setQuantity(new BigDecimal(quantity));
        l.setStockDeductedQuantity(BigDecimal.ZERO);
        l.setDeliveredQuantity(BigDecimal.ZERO);
        l.setRefundedQuantity(BigDecimal.ZERO);
        return l;
    }

    private static Sale sale(String status, String paid, String total, SaleLine... lines) {
        Sale s = withId(new Sale(), 10L);
        s.setStatus(status);
        s.setPaidAmount(new BigDecimal(paid));
        s.setGrandTotal(new BigDecimal(total));
        s.setLines(new ArrayList<>(List.of(lines)));
        for (SaleLine l : lines) {
            l.setSale(s);
        }
        return s;
    }

    private void lockedSale(Sale sale) {
        when(saleRepository.findByIdForUpdate(sale.getId())).thenReturn(Optional.of(sale));
    }

    /** Past a guard, the first thing the existing flow does is look the signed-in user up; no such user stops it there. */
    private void assertFlowContinuesPastTheGuard(Runnable call) {
        when(userRepository.findByEmail("tester")).thenReturn(Optional.empty());
        try (MockedStatic<SecurityUtil> sec = mockStatic(SecurityUtil.class)) {
            sec.when(SecurityUtil::currentUsername).thenReturn("tester");
            ApiException e = assertThrows(ApiException.class, call::run);
            assertEquals("User not found", e.getMessage(), "the new guard must not have refused this sale");
        }
    }

    private void verifyNoMoneyCustomerLoyaltyCashOrStockWrite() {
        verify(saleRepository, never()).save(org.mockito.ArgumentMatchers.any());
        verifyNoInteractions(paymentRepository, customerRepository, creditAccountRepository, loyaltyService,
                cashEventService, stockItemRepository, stockMovementRepository, auditService, userRepository,
                shiftRepository, creditCollectionService);
    }

    private SaleDtos.PayRequest payRequest() {
        SaleDtos.PaymentRequest payment = new SaleDtos.PaymentRequest();
        payment.setMethod("CASH");
        payment.setAmount(new BigDecimal("5.00"));
        SaleDtos.PayRequest request = new SaleDtos.PayRequest();
        request.setPayments(List.of(payment));
        return request;
    }

    // ── pay ─────────────────────────────────────────────────────────────

    @Test
    void pay_onAPartiallyRefundedSale_isRejected_withNoSideEffects() {
        Sale sale = sale("PARTIALLY_REFUNDED", "5.00", "10.00", line(1L, "2"));
        lockedSale(sale);

        ApiException e = assertThrows(ApiException.class, () -> service.pay(10L, payRequest()));

        assertEquals("Cannot take a payment on a refunded or partially refunded sale", e.getMessage());
        assertEquals("PARTIALLY_REFUNDED", sale.getStatus());
        assertEquals(0, new BigDecimal("5.00").compareTo(sale.getPaidAmount()));
        verifyNoMoneyCustomerLoyaltyCashOrStockWrite();
    }

    @Test
    void pay_onARefundedSale_isRejected_withNoSideEffects() {
        Sale sale = sale("REFUNDED", "0.00", "10.00", line(1L, "2"));
        lockedSale(sale);

        ApiException e = assertThrows(ApiException.class, () -> service.pay(10L, payRequest()));

        assertEquals("Cannot take a payment on a refunded or partially refunded sale", e.getMessage());
        assertEquals("REFUNDED", sale.getStatus());
        verifyNoMoneyCustomerLoyaltyCashOrStockWrite();
    }

    @Test
    void pay_onAMoneyOnlyPartialRefund_isRejected_evenThoughNoLineQuantityWasRefunded() {
        Sale sale = sale("PARTIALLY_REFUNDED", "6.00", "10.00", line(1L, "2")); // refundedQuantity stays 0
        lockedSale(sale);

        assertThrows(ApiException.class, () -> service.pay(10L, payRequest()));

        verifyNoMoneyCustomerLoyaltyCashOrStockWrite();
    }

    @Test
    void pay_whenTheStatusLooksOpenButALineWasRefunded_isRejected() {
        SaleLine refunded = line(1L, "2");
        refunded.setRefundedQuantity(new BigDecimal("1"));
        Sale sale = sale("HOLD", "0.00", "10.00", refunded);
        lockedSale(sale);

        assertThrows(ApiException.class, () -> service.pay(10L, payRequest()));

        verifyNoMoneyCustomerLoyaltyCashOrStockWrite();
    }

    @Test
    void pay_whenTheStatusLooksOpenButACreditReturnWasRecorded_isRejected() {
        Sale sale = sale("HOLD", "0.00", "10.00", line(1L, "2"));
        sale.setCreditReturnAmount(new BigDecimal("3.00"));
        lockedSale(sale);

        assertThrows(ApiException.class, () -> service.pay(10L, payRequest()));

        verifyNoMoneyCustomerLoyaltyCashOrStockWrite();
    }

    @Test
    void pay_takesTheLockedRead_notThePlainOne() {
        Sale sale = sale("REFUNDED", "0.00", "10.00", line(1L, "2"));
        lockedSale(sale);

        assertThrows(ApiException.class, () -> service.pay(10L, payRequest()));

        verify(saleRepository).findByIdForUpdate(10L);
        verify(saleRepository, never()).findById(10L);
    }

    @ParameterizedTest
    @ValueSource(strings = {"DRAFT", "HOLD", "IN_PROGRESS"})
    void pay_onAnOpenSale_isNotRefusedByTheNewGuard(String status) {
        Sale sale = sale(status, "0.00", "10.00", line(1L, "2"));
        lockedSale(sale);

        assertFlowContinuesPastTheGuard(() -> service.pay(10L, payRequest()));
    }

    @Test
    void pay_onAFullyReturnedCreditSale_keepsItsExistingNoOpPath() {
        // a credit sale returned in full has grand total 0 and status REFUNDED: nothing is owed, so pay already answered
        // with the sale unchanged; the new guard must leave that alone (here the flow reaches the shift lookup first)
        Sale sale = sale("REFUNDED", "0.00", "0.00", line(1L, "2"));
        lockedSale(sale);

        assertFlowContinuesPastTheGuard(() -> service.pay(10L, payRequest()));
    }

    @Test
    void pay_onASettledPartiallyRefundedCreditSale_keepsItsExistingNoOpPath() {
        Sale sale = sale("PARTIALLY_REFUNDED", "4.00", "4.00", line(1L, "2"));
        sale.setCreditReturnAmount(new BigDecimal("6.00"));
        lockedSale(sale);

        assertFlowContinuesPastTheGuard(() -> service.pay(10L, payRequest()));
    }

    @Test
    void pay_onAPaidSale_keepsItsExistingNoOpPath() {
        Sale sale = sale("PAID", "10.00", "10.00", line(1L, "2"));
        lockedSale(sale);

        assertFlowContinuesPastTheGuard(() -> service.pay(10L, payRequest()));
    }

    // ── credit ──────────────────────────────────────────────────────────

    @Test
    void credit_onAPartiallyRefundedSale_isRejected_withNoSideEffects() {
        Sale sale = sale("PARTIALLY_REFUNDED", "5.00", "10.00", line(1L, "2"));
        lockedSale(sale);

        ApiException e = assertThrows(ApiException.class, () -> service.credit(10L, null));

        assertEquals("Cannot credit a partially refunded sale", e.getMessage());
        assertEquals("PARTIALLY_REFUNDED", sale.getStatus());
        verifyNoMoneyCustomerLoyaltyCashOrStockWrite();
    }

    @Test
    void credit_whenTheStatusLooksOpenButALineWasRefunded_isRejected() {
        SaleLine refunded = line(1L, "2");
        refunded.setRefundedQuantity(new BigDecimal("1"));
        Sale sale = sale("HOLD", "0.00", "10.00", refunded);
        lockedSale(sale);

        assertThrows(ApiException.class, () -> service.credit(10L, null));

        verifyNoMoneyCustomerLoyaltyCashOrStockWrite();
    }

    @Test
    void credit_takesTheLockedRead_notThePlainOne() {
        lockedSale(sale("PARTIALLY_REFUNDED", "5.00", "10.00", line(1L, "2")));

        assertThrows(ApiException.class, () -> service.credit(10L, null));

        verify(saleRepository).findByIdForUpdate(10L);
        verify(saleRepository, never()).findById(10L);
    }

    @ParameterizedTest
    @ValueSource(strings = {"DRAFT", "HOLD", "IN_PROGRESS"})
    void credit_onAnOpenSale_isNotRefusedByTheNewGuard(String status) {
        Sale sale = sale(status, "0.00", "10.00", line(1L, "2"));
        lockedSale(sale);

        assertFlowContinuesPastTheGuard(() -> service.credit(10L, null));
    }

    // ── void / delete / update with stock or delivery history ───────────

    private SaleLine deducted() {
        SaleLine l = line(1L, "5");
        l.setStockDeductedQuantity(new BigDecimal("2"));
        return l;
    }

    private SaleLine delivered() {
        SaleLine l = line(1L, "5");
        l.setDeliveredQuantity(new BigDecimal("2"));
        return l;
    }

    private void assertSaleUntouched(Sale sale, String status) {
        assertEquals(status, sale.getStatus());
        verify(saleRepository, never()).save(org.mockito.ArgumentMatchers.any());
        verifyNoInteractions(stockItemRepository, stockMovementRepository, customerRepository, creditAccountRepository,
                loyaltyService, auditService, cashEventService);
    }

    @Test
    void voidSale_withStockDeducted_isRejected_andRestoresNothing() {
        Sale sale = sale("HOLD", "0.00", "10.00", deducted());
        sale.setStockApplied(false);
        lockedSale(sale);

        ApiException e = assertThrows(ApiException.class, () -> service.voidSale(10L, "cancel"));

        assertTrue(e.getMessage().startsWith("This sale cannot be voided"), e.getMessage());
        assertEquals(0, new BigDecimal("2").compareTo(sale.getLines().get(0).getStockDeductedQuantity()),
                "the counter must be left exactly as it was");
        assertSaleUntouched(sale, "HOLD");
    }

    @Test
    void voidSale_withADeliveredQuantity_isRejected() {
        Sale sale = sale("DRAFT", "0.00", "10.00", delivered());
        lockedSale(sale);

        assertThrows(ApiException.class, () -> service.voidSale(10L, "cancel"));

        assertSaleUntouched(sale, "DRAFT");
    }

    @Test
    void voidSale_whenOnlyACancelledDeliveryNoteStillPointsAtALine_isRejected() {
        SaleLine l = line(1L, "5"); // every counter is zero: only the foreign-key reference is left
        Sale sale = sale("HOLD", "0.00", "10.00", l);
        when(saleRepository.countDeliveryNoteLinesForSaleLines(anyCollection())).thenReturn(1L);
        lockedSale(sale);

        assertThrows(ApiException.class, () -> service.voidSale(10L, "cancel"));

        verify(saleRepository).countDeliveryNoteLinesForSaleLines(List.of(1L));
        assertSaleUntouched(sale, "HOLD");
    }

    @Test
    void voidSale_takesTheLockedRead_notThePlainOne() {
        Sale sale = sale("HOLD", "0.00", "10.00", deducted());
        lockedSale(sale);

        assertThrows(ApiException.class, () -> service.voidSale(10L, "cancel"));

        verify(saleRepository).findByIdForUpdate(10L);
        verify(saleRepository, never()).findById(10L);
    }

    @Test
    void deleteSale_withStockDeducted_isRejected_andChangesNothing() {
        Sale sale = sale("HOLD", "0.00", "10.00", deducted());
        lockedSale(sale);

        ApiException e = assertThrows(ApiException.class, () -> service.deleteSale(10L, "oops"));

        assertTrue(e.getMessage().startsWith("This sale cannot be deleted"), e.getMessage());
        assertSaleUntouched(sale, "HOLD");
    }

    @Test
    void deleteSale_withADeliveryNoteReference_isRejected() {
        Sale sale = sale("HOLD", "0.00", "10.00", line(1L, "5"));
        when(saleRepository.countDeliveryNoteLinesForSaleLines(anyCollection())).thenReturn(2L);
        lockedSale(sale);

        assertThrows(ApiException.class, () -> service.deleteSale(10L, "oops"));

        assertSaleUntouched(sale, "HOLD");
    }

    @Test
    void update_withStockDeducted_isRejected_beforeAnythingOnTheSaleIsChanged() {
        SaleLine deducted = deducted();
        Sale sale = sale("DRAFT", "0.00", "10.00", deducted);
        sale.setDisplayName("Original");
        lockedSale(sale);
        SaleDtos.SaleLineRequest lineRequest = new SaleDtos.SaleLineRequest();
        lineRequest.setProductId(5L);
        lineRequest.setQuantity(new BigDecimal("1"));
        SaleDtos.SaleCreateRequest request = new SaleDtos.SaleCreateRequest();
        request.setDisplayName("Changed");
        request.setLines(List.of(lineRequest));

        ApiException e = assertThrows(ApiException.class, () -> service.update(10L, request));

        assertTrue(e.getMessage().startsWith("This sale cannot be edited"), e.getMessage());
        assertEquals("Original", sale.getDisplayName());
        assertEquals(1, sale.getLines().size());
        assertSame(deducted, sale.getLines().get(0));
        verify(productRepository, never()).findById(org.mockito.ArgumentMatchers.any());
        assertSaleUntouched(sale, "DRAFT");
    }

    @Test
    void update_withADeliveryNoteReference_isRejected() {
        Sale sale = sale("HOLD", "0.00", "10.00", line(1L, "5"));
        when(saleRepository.countDeliveryNoteLinesForSaleLines(anyCollection())).thenReturn(1L);
        lockedSale(sale);
        SaleDtos.SaleLineRequest lineRequest = new SaleDtos.SaleLineRequest();
        lineRequest.setProductId(5L);
        lineRequest.setQuantity(new BigDecimal("1"));
        SaleDtos.SaleCreateRequest request = new SaleDtos.SaleCreateRequest();
        request.setLines(List.of(lineRequest));

        assertThrows(ApiException.class, () -> service.update(10L, request));

        assertSaleUntouched(sale, "HOLD");
    }

    // ── the history check itself ────────────────────────────────────────

    @Test
    void history_isFalse_forLinesWithNoStockNoDeliveryAndNoReference() {
        List<SaleLine> lines = List.of(line(1L, "5"), line(2L, "3"));

        assertFalse(service.hasStockOrDeliveryHistory(lines));

        verify(saleRepository).countDeliveryNoteLinesForSaleLines(List.of(1L, 2L));
    }

    @Test
    void history_isTrueFromACounter_withoutAskingTheDatabase() {
        assertTrue(service.hasStockOrDeliveryHistory(List.of(line(1L, "5"), deducted())));

        verify(saleRepository, never()).countDeliveryNoteLinesForSaleLines(anyCollection());
    }

    @Test
    void history_isFalse_forNoLines_andNeverQueriesWithAnEmptyList() {
        assertFalse(service.hasStockOrDeliveryHistory(List.of()));
        assertFalse(service.hasStockOrDeliveryHistory(null));

        verify(saleRepository, never()).countDeliveryNoteLinesForSaleLines(anyCollection());
    }

    @Test
    void history_ignoresLinesThatHaveNoIdYet_andNullCounters() {
        SaleLine unsaved = new SaleLine(); // a line built in memory, never persisted: no id, null counters
        unsaved.setQuantity(BigDecimal.ONE);
        unsaved.setStockDeductedQuantity(null);
        unsaved.setDeliveredQuantity(null);

        assertFalse(service.hasStockOrDeliveryHistory(List.of(unsaved)));

        verify(saleRepository, never()).countDeliveryNoteLinesForSaleLines(anyCollection());
    }

    // ── store resolution of refunds / repayments (P2) ───────────────────

    private static Store storeOf(long id) {
        return withId(new Store(), id);
    }

    private static Shift shiftOf(long id, Store store, Register register) {
        Shift shift = withId(new Shift(), id);
        shift.setStatus("OPEN");
        shift.setStore(store);
        shift.setRegister(register);
        return shift;
    }

    /** A tracked-stock line that already had {@code deducted} taken from stock, so refunding it restores stock. */
    private static SaleLine trackedLine(long id, String quantity, String deducted) {
        SaleLine l = line(id, quantity);
        l.getProduct().setTrackInventory(true);
        l.setStockDeductedQuantity(new BigDecimal(deducted));
        return l;
    }

    private static SaleDtos.RefundRequest refundOf(long saleLineId, String quantity, String amount) {
        SaleDtos.RefundLineRequest refundLine = new SaleDtos.RefundLineRequest();
        refundLine.setSaleLineId(saleLineId);
        refundLine.setQuantity(new BigDecimal(quantity));
        SaleDtos.RefundRequest request = new SaleDtos.RefundRequest();
        request.setLines(List.of(refundLine));
        request.setAmount(new BigDecimal(amount));
        request.setMethod("CASH");
        return request;
    }

    /** "tester" is signed in with one OPEN shift (the one that would receive the refund / repayment). */
    private <T> T asOperatorWithShift(Shift operatorShift, java.util.function.Supplier<T> call) {
        User operator = withId(new User(), 7L);
        when(userRepository.findByEmail("tester")).thenReturn(Optional.of(operator));
        when(shiftRepository.findByOpenedByIdAndStatus(7L, "OPEN")).thenReturn(List.of(operatorShift));
        when(shiftRepository.lockStatusById(operatorShift.getId())).thenReturn("OPEN");
        when(saleRepository.save(org.mockito.ArgumentMatchers.any(Sale.class)))
                .thenAnswer(invocation -> invocation.getArgument(0));
        try (MockedStatic<SecurityUtil> sec = mockStatic(SecurityUtil.class)) {
            sec.when(SecurityUtil::currentUsername).thenReturn("tester");
            return call.get();
        }
    }

    private void verifyNoPaymentStockOrSaleWrite() {
        verifyNoInteractions(paymentRepository, stockMovementRepository, cashEventService, loyaltyService);
        verify(stockItemRepository, never()).save(org.mockito.ArgumentMatchers.any());
        verify(saleRepository, never()).save(org.mockito.ArgumentMatchers.any());
    }

    @Test
    void refund_stockReturning_shiftlessSale_inAMultiStoreInstall_isRejectedBeforeAnyWrite() {
        Sale sale = sale("PAID", "40.00", "40.00", trackedLine(1L, "4", "4"));
        lockedSale(sale);
        when(storeRepository.findAll()).thenReturn(List.of(storeOf(1L), storeOf(2L)));
        Shift operatorShift = shiftOf(70L, storeOf(2L), null);

        ApiException e = assertThrows(ApiException.class,
                () -> asOperatorWithShift(operatorShift, () -> service.refund(10L, refundOf(1L, "1", "10.00"))));

        assertTrue(e.getMessage().contains("Cannot determine which store"), e.getMessage());
        assertEquals(null, sale.getShift(), "the operator's shift must not be back-filled onto the sale");
        assertEquals(0, new BigDecimal("40.00").compareTo(sale.getPaidAmount()));
        verifyNoPaymentStockOrSaleWrite();
    }

    @Test
    void refund_stockReturning_shiftlessSale_inASingleStoreInstall_restocksThatStore() {
        SaleLine tracked = trackedLine(1L, "4", "4");
        Sale sale = sale("PAID", "40.00", "40.00", tracked);
        lockedSale(sale);
        Store only = storeOf(1L);
        when(storeRepository.findAll()).thenReturn(List.of(only));
        StockItem stockItem = new StockItem();
        stockItem.setQuantity(new BigDecimal("6"));
        when(stockItemRepository.findByProductIdAndStoreIdForUpdate(5L, 1L)).thenReturn(Optional.of(stockItem));
        when(productRepository.findByIdForUpdate(5L)).thenReturn(Optional.of(tracked.getProduct()));
        Shift operatorShift = shiftOf(70L, only, null);

        asOperatorWithShift(operatorShift, () -> service.refund(10L, refundOf(1L, "1", "10.00")));

        org.mockito.ArgumentCaptor<StockMovement> movement = org.mockito.ArgumentCaptor.forClass(StockMovement.class);
        verify(stockMovementRepository).save(movement.capture());
        assertSame(only, movement.getValue().getStore());
        assertEquals(0, new BigDecimal("7").compareTo(stockItem.getQuantity()));
        assertSame(operatorShift, sale.getShift(), "the existing shift back-fill is kept");
    }

    @Test
    void refund_moneyOnly_shiftlessSale_inAMultiStoreInstall_isStillSupported() {
        Sale sale = sale("PAID", "40.00", "40.00", trackedLine(1L, "4", "0")); // nothing was deducted: no stock to restore
        lockedSale(sale);
        when(storeRepository.findAll()).thenReturn(List.of(storeOf(1L), storeOf(2L)));
        Shift operatorShift = shiftOf(70L, storeOf(2L), null);

        asOperatorWithShift(operatorShift, () -> service.refund(10L, refundOf(1L, "1", "10.00")));

        org.mockito.ArgumentCaptor<Payment> payment = org.mockito.ArgumentCaptor.forClass(Payment.class);
        verify(paymentRepository).save(payment.capture());
        assertEquals(0, new BigDecimal("-10.00").compareTo(payment.getValue().getAmount()));
        assertEquals(2L, payment.getValue().getStore().getId(), "booked to the receiving shift's own store");
        assertSame(operatorShift, sale.getShift(), "the existing shift back-fill is kept");
        verifyNoInteractions(stockMovementRepository);
    }

    @Test
    void refundCreditSale_stockReturning_shiftlessSale_inAMultiStoreInstall_isRejectedBeforeAnyWrite() {
        Sale sale = sale("CREDIT", "20.00", "40.00", trackedLine(1L, "4", "4")); // 20 paid: a 10 return needs no approval
        lockedSale(sale);
        when(storeRepository.findAll()).thenReturn(List.of(storeOf(1L), storeOf(2L)));
        Shift operatorShift = shiftOf(70L, storeOf(2L), null);

        ApiException e = assertThrows(ApiException.class,
                () -> asOperatorWithShift(operatorShift, () -> service.refund(10L, refundOf(1L, "1", "10.00"))));

        assertTrue(e.getMessage().contains("Cannot determine which store"), e.getMessage());
        assertEquals(null, sale.getShift());
        assertEquals(0, new BigDecimal("40.00").compareTo(sale.getGrandTotal()));
        verifyNoPaymentStockOrSaleWrite();
    }

    @Test
    void repay_shiftlessCreditSale_inAMultiStoreInstall_isSupported_andNeverPicksTheFirstStore() {
        Sale sale = sale("CREDIT", "0.00", "40.00", trackedLine(1L, "4", "4"));
        sale.setCustomer(withId(new Customer(), 3L));
        lockedSale(sale);
        when(storeRepository.findAll()).thenReturn(List.of(storeOf(1L), storeOf(2L)));
        Shift legacyOperatorShift = shiftOf(70L, null, null); // no store of its own, no register: nothing reliable

        SaleDtos.CreditRepaymentRequest request = new SaleDtos.CreditRepaymentRequest();
        request.setAmount(new BigDecimal("10.00"));
        request.setMethod("CASH");
        asOperatorWithShift(legacyOperatorShift, () -> service.repayCreditSale(10L, request));

        org.mockito.ArgumentCaptor<Payment> payment = org.mockito.ArgumentCaptor.forClass(Payment.class);
        verify(paymentRepository).save(payment.capture());
        assertEquals(null, payment.getValue().getStore(), "an unresolvable store stays null");
        verify(storeRepository, never()).findAll();
        assertSame(legacyOperatorShift, sale.getShift(), "the existing shift back-fill is kept");
    }

    @Test
    void repay_whenTheSalesLegacyShiftHasOnlyARegisterStore_aShiftOfAnotherStoreIsRejected() {
        Register register = withId(new Register(), 4L);
        register.setStore(storeOf(1L));
        Sale sale = sale("CREDIT", "0.00", "40.00", line(1L, "4"));
        sale.setCustomer(withId(new Customer(), 3L));
        sale.setShift(shiftOf(60L, null, register)); // opened before shifts carried a store
        lockedSale(sale);
        Shift otherStoreShift = shiftOf(70L, storeOf(2L), null);

        SaleDtos.CreditRepaymentRequest request = new SaleDtos.CreditRepaymentRequest();
        request.setAmount(new BigDecimal("10.00"));
        request.setMethod("CASH");
        ApiException e = assertThrows(ApiException.class,
                () -> asOperatorWithShift(otherStoreShift, () -> service.repayCreditSale(10L, request)));

        // the operator's shift is filtered out for not being in the sale's (register-derived) store 1, so none is left
        assertEquals("Open a shift before processing sales", e.getMessage());
        verifyNoInteractions(paymentRepository, cashEventService);
    }

    @Test
    void repay_whenTheSalesLegacyShiftHasOnlyARegisterStore_aShiftOfThatStoreIsAccepted() {
        Register register = withId(new Register(), 4L);
        register.setStore(storeOf(1L));
        Sale sale = sale("CREDIT", "0.00", "40.00", line(1L, "4"));
        sale.setCustomer(withId(new Customer(), 3L));
        sale.setShift(shiftOf(60L, null, register));
        lockedSale(sale);
        Shift sameStoreShift = shiftOf(70L, storeOf(1L), null);

        SaleDtos.CreditRepaymentRequest request = new SaleDtos.CreditRepaymentRequest();
        request.setAmount(new BigDecimal("10.00"));
        request.setMethod("CASH");
        asOperatorWithShift(sameStoreShift, () -> service.repayCreditSale(10L, request));

        verify(paymentRepository).save(org.mockito.ArgumentMatchers.any(Payment.class));
    }
}
