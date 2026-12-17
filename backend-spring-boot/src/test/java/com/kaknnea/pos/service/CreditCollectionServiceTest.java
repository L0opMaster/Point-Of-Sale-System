package com.kaknnea.pos.service;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertSame;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.lenient;
import static org.mockito.Mockito.mockStatic;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;

import com.kaknnea.pos.domain.Customer;
import com.kaknnea.pos.domain.CustomerCreditOpeningBalance;
import com.kaknnea.pos.domain.Payment;
import com.kaknnea.pos.domain.Register;
import com.kaknnea.pos.domain.Sale;
import com.kaknnea.pos.domain.Shift;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.dto.CreditCollectionDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.CustomerAdjustmentRepository;
import com.kaknnea.pos.repository.CustomerCreditAccountRepository;
import com.kaknnea.pos.repository.CustomerCreditAllocationRepository;
import com.kaknnea.pos.repository.CustomerCreditOpeningBalanceRepository;
import com.kaknnea.pos.repository.CustomerRepository;
import com.kaknnea.pos.repository.PaymentRepository;
import com.kaknnea.pos.repository.SaleRepository;
import com.kaknnea.pos.repository.ShiftRepository;
import com.kaknnea.pos.repository.StoreRepository;
import com.kaknnea.pos.repository.TransactionRepository;
import com.kaknnea.pos.util.SecurityUtil;
import java.math.BigDecimal;
import java.time.Instant;
import java.util.List;
import java.util.Optional;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.ArgumentCaptor;
import org.mockito.Mock;
import org.mockito.MockedStatic;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.test.util.ReflectionTestUtils;

@ExtendWith(MockitoExtension.class)
class CreditCollectionServiceTest {

    @Mock
    private CustomerRepository customerRepository;
    @Mock
    private SaleRepository saleRepository;
    @Mock
    private PaymentRepository paymentRepository;
    @Mock
    private TransactionRepository transactionRepository;
    @Mock
    private StoreRepository storeRepository;
    @Mock
    private CustomerCreditOpeningBalanceRepository openingBalanceRepository;
    @Mock
    private CustomerCreditAllocationRepository allocationRepository;
    @Mock
    private CustomerCreditAccountRepository creditAccountRepository;
    @Mock
    private CustomerAdjustmentRepository adjustmentRepository;
    @Mock
    private LoyaltyService loyaltyService;
    // Pre-existing gap: resolveShiftForCollection() (called by every collect()
    // request) reads these two, but they were never wired into this test —
    // wiring them here is test-infrastructure only, no CreditCollectionService
    // behavior changes. See the class-level note in setUp() below.
    @Mock
    private com.kaknnea.pos.repository.UserRepository userRepository;
    @Mock
    private com.kaknnea.pos.repository.BusinessSettingsRepository businessSettingsRepository;
    @Mock
    private ShiftRepository shiftRepository;

    private CreditCollectionService service;

    private Customer customer;

    @BeforeEach
    void setUp() {
        service = new CreditCollectionService();
        ReflectionTestUtils.setField(service, "customerRepository", customerRepository);
        ReflectionTestUtils.setField(service, "saleRepository", saleRepository);
        ReflectionTestUtils.setField(service, "paymentRepository", paymentRepository);
        ReflectionTestUtils.setField(service, "transactionRepository", transactionRepository);
        ReflectionTestUtils.setField(service, "storeRepository", storeRepository);
        ReflectionTestUtils.setField(service, "openingBalanceRepository", openingBalanceRepository);
        ReflectionTestUtils.setField(service, "allocationRepository", allocationRepository);
        ReflectionTestUtils.setField(service, "creditAccountRepository", creditAccountRepository);
        ReflectionTestUtils.setField(service, "adjustmentRepository", adjustmentRepository);
        ReflectionTestUtils.setField(service, "loyaltyService", loyaltyService);
        ReflectionTestUtils.setField(service, "userRepository", userRepository);
        ReflectionTestUtils.setField(service, "businessSettingsRepository", businessSettingsRepository);
        ReflectionTestUtils.setField(service, "shiftRepository", shiftRepository);
        // resolveShiftForCollection() falls back to "is a shift required at all"
        // only once it can't find the actor's own open shift — SecurityUtil
        // has no authenticated user in a plain unit test, so it always takes
        // that fallback. Defaulting requireShiftForSales=false here keeps
        // every pre-existing test's collect() call reaching its actual
        // allocation logic instead of failing on an unrelated shift check.
        com.kaknnea.pos.domain.BusinessSettings settings = new com.kaknnea.pos.domain.BusinessSettings();
        settings.setRequireShiftForSales(false);
        lenient().when(businessSettingsRepository.findFirstByOrderByIdAsc()).thenReturn(Optional.of(settings));

        customer = new Customer();
        customer.setId(1L);
        customer.setCustomerCode("CUST-CREDIT-T01");
        customer.setType("INDIVIDUAL");
        customer.setNameEn("Credit Test");
        customer.setNameKm("");
        customer.setPhone("099123456");
        customer.setCreditLimit(new BigDecimal("500.00"));
        customer.setCreditBalance(new BigDecimal("60.00"));
        lenient().when(customerRepository.findById(1L)).thenReturn(Optional.of(customer));
        lenient().when(customerRepository.findByIdForUpdate(1L)).thenReturn(Optional.of(customer));
        lenient().when(adjustmentRepository.findByCustomerIdOrderByCreatedAtDesc(1L)).thenReturn(List.of());
    }

    @Test
    void previewCollection_allocatesFifo_openingBalanceThenCreditSales() {
        CustomerCreditOpeningBalance opening = new CustomerCreditOpeningBalance();
        opening.setId(11L);
        opening.setCustomer(customer);
        opening.setRemainingAmount(new BigDecimal("10.00"));
        opening.setCreatedAt(Instant.parse("2026-01-01T00:00:00Z"));

        Sale firstDue = new Sale();
        firstDue.setId(21L);
        firstDue.setSaleNumber("INV-21");
        firstDue.setStatus("CREDIT");
        firstDue.setGrandTotal(new BigDecimal("20.00"));
        firstDue.setPaidAmount(BigDecimal.ZERO);
        firstDue.setCreditDueAt(Instant.parse("2026-02-01T00:00:00Z"));
        firstDue.setCreatedAt(Instant.parse("2026-01-15T00:00:00Z"));

        Sale secondDue = new Sale();
        secondDue.setId(22L);
        secondDue.setSaleNumber("INV-22");
        secondDue.setStatus("CREDIT");
        secondDue.setGrandTotal(new BigDecimal("100.00"));
        secondDue.setPaidAmount(BigDecimal.ZERO);
        secondDue.setCreditDueAt(Instant.parse("2026-03-01T00:00:00Z"));
        secondDue.setCreatedAt(Instant.parse("2026-01-20T00:00:00Z"));

        when(openingBalanceRepository.findByCustomerIdAndRemainingAmountGreaterThanOrderByCreatedAtAsc(
                1L, BigDecimal.ZERO))
                .thenReturn(List.of(opening));
        when(saleRepository.findByCustomerIdAndStatusOrderByCreditDueAtAscCreatedAtAsc(1L, "CREDIT"))
                .thenReturn(List.of(firstDue, secondDue));

        CreditCollectionDtos.PreviewResponse preview = service.previewCollection(1L, new BigDecimal("25.00"),
                "FIFO");

        assertTrue(preview.isValid());
        assertEquals(new BigDecimal("25.00"), preview.getAmountAllocatable());
        assertEquals(new BigDecimal("0.00"), preview.getAmountUnallocated());
        assertEquals(2, preview.getAllocations().size());

        CreditCollectionDtos.AllocationRow row1 = preview.getAllocations().get(0);
        assertEquals("OPENING_BALANCE", row1.getTargetType());
        assertEquals(11L, row1.getOpeningBalanceId());
        assertEquals(new BigDecimal("10.00"), row1.getAllocatedAmount());

        CreditCollectionDtos.AllocationRow row2 = preview.getAllocations().get(1);
        assertEquals("SALE", row2.getTargetType());
        assertEquals(21L, row2.getSaleId());
        assertEquals(new BigDecimal("15.00"), row2.getAllocatedAmount());
    }

    @Test
    void collect_withSameIdempotencyKey_returnsExistingPaymentWithoutCreatingNew() {
        Payment existing = Payment.builder()
                .id(99L)
                .customer(customer)
                .amount(new BigDecimal("12.50"))
                .referenceNumber("COLLECT-1-KEY-001")
                .status(Payment.PaymentStatus.COMPLETED)
                .build();

        when(paymentRepository.findByReferenceNumber("COLLECT-1-KEY-001"))
                .thenReturn(Optional.of(existing));
        when(allocationRepository.findByCustomerIdOrderByCreatedAtDesc(1L)).thenReturn(List.of());

        CreditCollectionDtos.CollectRequest request = new CreditCollectionDtos.CollectRequest();
        request.setAmount(new BigDecimal("12.50"));
        request.setPaymentMethod("CASH");
        request.setStrategy("FIFO");
        request.setIdempotencyKey("KEY-001");

        CreditCollectionDtos.CollectResponse response = service.collect(1L, request);

        assertNotNull(response);
        assertEquals(99L, response.getPaymentId());
        // Payment references are formatted PAY-YYYY-NNNNN (DocumentNumberUtil.format), the year being the current one.
        assertTrue(response.getReferenceNumber().matches("PAY-\\d{4}-00099"), response.getReferenceNumber());
        verify(paymentRepository, never()).save(any(Payment.class));
    }

    @Test
    void collect_withManualAllocations_appliesManualRows() {
        CustomerCreditOpeningBalance opening = new CustomerCreditOpeningBalance();
        opening.setId(11L);
        opening.setCustomer(customer);
        opening.setRemainingAmount(new BigDecimal("20.00"));
        opening.setCreatedAt(Instant.parse("2026-01-01T00:00:00Z"));

        Sale creditSale = new Sale();
        creditSale.setId(21L);
        creditSale.setCustomer(customer);
        creditSale.setSaleNumber("INV-21");
        creditSale.setStatus("CREDIT");
        creditSale.setGrandTotal(new BigDecimal("50.00"));
        creditSale.setPaidAmount(new BigDecimal("10.00"));
        creditSale.setCreditDueAt(Instant.parse("2026-02-01T00:00:00Z"));
        creditSale.setCreatedAt(Instant.parse("2026-01-15T00:00:00Z"));

        Payment savedPayment = Payment.builder()
                .id(701L)
                .customer(customer)
                .amount(new BigDecimal("15.00"))
                .referenceNumber("COLLECT-1-MAN-001")
                .status(Payment.PaymentStatus.COMPLETED)
                .build();

        when(paymentRepository.findByReferenceNumber("COLLECT-1-MAN-001"))
                .thenReturn(Optional.empty());
        when(openingBalanceRepository.findByCustomerIdAndRemainingAmountGreaterThanOrderByCreatedAtAsc(
                1L, BigDecimal.ZERO))
                .thenReturn(List.of(opening));
        when(saleRepository.findByCustomerIdAndStatusOrderByCreditDueAtAscCreatedAtAsc(1L, "CREDIT"))
                .thenReturn(List.of(creditSale));
        when(paymentRepository.save(any(Payment.class))).thenReturn(savedPayment);
        when(saleRepository.findByIdForUpdate(21L)).thenReturn(Optional.of(creditSale));
        when(openingBalanceRepository.findByIdForUpdate(11L)).thenReturn(Optional.of(opening));
        when(allocationRepository.findByCustomerIdOrderByCreatedAtDesc(1L)).thenReturn(List.of());

        CreditCollectionDtos.AllocationInput saleInput = new CreditCollectionDtos.AllocationInput();
        saleInput.setTargetType("SALE");
        saleInput.setSaleId(21L);
        saleInput.setAllocatedAmount(new BigDecimal("10.00"));

        CreditCollectionDtos.AllocationInput openingInput = new CreditCollectionDtos.AllocationInput();
        openingInput.setTargetType("OPENING_BALANCE");
        openingInput.setOpeningBalanceId(11L);
        openingInput.setAllocatedAmount(new BigDecimal("5.00"));

        CreditCollectionDtos.CollectRequest request = new CreditCollectionDtos.CollectRequest();
        request.setAmount(new BigDecimal("15.00"));
        request.setPaymentMethod("CASH");
        request.setIdempotencyKey("MAN-001");
        request.setAllocations(List.of(saleInput, openingInput));

        CreditCollectionDtos.CollectResponse response = service.collect(1L, request);
        assertEquals(701L, response.getPaymentId());
        verify(paymentRepository).save(any(Payment.class));
        verify(saleRepository).save(any(Sale.class));
        verify(openingBalanceRepository).save(any(CustomerCreditOpeningBalance.class));
    }

    @Test
    void collect_withManualAllocation_fullyRepaysSale_settlesLoyaltyPoints() {
        Sale creditSale = new Sale();
        creditSale.setId(22L);
        creditSale.setCustomer(customer);
        creditSale.setSaleNumber("INV-22");
        creditSale.setStatus("CREDIT");
        creditSale.setGrandTotal(new BigDecimal("50.00"));
        creditSale.setPaidAmount(new BigDecimal("40.00"));

        Payment savedPayment = Payment.builder()
                .id(702L)
                .customer(customer)
                .amount(new BigDecimal("10.00"))
                .referenceNumber("COLLECT-1-FULL-001")
                .status(Payment.PaymentStatus.COMPLETED)
                .build();

        when(paymentRepository.findByReferenceNumber("COLLECT-1-FULL-001")).thenReturn(Optional.empty());
        when(openingBalanceRepository.findByCustomerIdAndRemainingAmountGreaterThanOrderByCreatedAtAsc(
                1L, BigDecimal.ZERO)).thenReturn(List.of());
        when(saleRepository.findByCustomerIdAndStatusOrderByCreditDueAtAscCreatedAtAsc(1L, "CREDIT"))
                .thenReturn(List.of(creditSale));
        when(paymentRepository.save(any(Payment.class))).thenReturn(savedPayment);
        when(saleRepository.findByIdForUpdate(22L)).thenReturn(Optional.of(creditSale));

        CreditCollectionDtos.AllocationInput saleInput = new CreditCollectionDtos.AllocationInput();
        saleInput.setTargetType("SALE");
        saleInput.setSaleId(22L);
        saleInput.setAllocatedAmount(new BigDecimal("10.00"));

        CreditCollectionDtos.CollectRequest request = new CreditCollectionDtos.CollectRequest();
        request.setAmount(new BigDecimal("10.00"));
        request.setPaymentMethod("CASH");
        request.setIdempotencyKey("FULL-001");
        request.setAllocations(List.of(saleInput));

        service.collect(1L, request);

        // Fully repaying a credit sale flips it to PAID exactly like an
        // instant pay() would — see CreditCollectionService#applyAllocations
        // — so loyalty must settle here too, not only on the /pay path.
        assertEquals("PAID", creditSale.getStatus());
        verify(loyaltyService).settlePoints(creditSale);
    }

    @Test
    void collect_withManualAllocation_partialRepaysSale_doesNotSettleLoyaltyPointsYet() {
        Sale creditSale = new Sale();
        creditSale.setId(23L);
        creditSale.setCustomer(customer);
        creditSale.setSaleNumber("INV-23");
        creditSale.setStatus("CREDIT");
        creditSale.setGrandTotal(new BigDecimal("50.00"));
        creditSale.setPaidAmount(new BigDecimal("10.00"));

        Payment savedPayment = Payment.builder()
                .id(703L)
                .customer(customer)
                .amount(new BigDecimal("10.00"))
                .referenceNumber("COLLECT-1-PART-001")
                .status(Payment.PaymentStatus.COMPLETED)
                .build();

        when(paymentRepository.findByReferenceNumber("COLLECT-1-PART-001")).thenReturn(Optional.empty());
        when(openingBalanceRepository.findByCustomerIdAndRemainingAmountGreaterThanOrderByCreatedAtAsc(
                1L, BigDecimal.ZERO)).thenReturn(List.of());
        when(saleRepository.findByCustomerIdAndStatusOrderByCreditDueAtAscCreatedAtAsc(1L, "CREDIT"))
                .thenReturn(List.of(creditSale));
        when(paymentRepository.save(any(Payment.class))).thenReturn(savedPayment);
        when(saleRepository.findByIdForUpdate(23L)).thenReturn(Optional.of(creditSale));

        CreditCollectionDtos.AllocationInput saleInput = new CreditCollectionDtos.AllocationInput();
        saleInput.setTargetType("SALE");
        saleInput.setSaleId(23L);
        saleInput.setAllocatedAmount(new BigDecimal("10.00"));

        CreditCollectionDtos.CollectRequest request = new CreditCollectionDtos.CollectRequest();
        request.setAmount(new BigDecimal("10.00"));
        request.setPaymentMethod("CASH");
        request.setIdempotencyKey("PART-001");
        request.setAllocations(List.of(saleInput));

        service.collect(1L, request);

        assertEquals("CREDIT", creditSale.getStatus());
        verify(loyaltyService, never()).settlePoints(any());
    }

    @Test
    void collect_withManualAllocations_sumMismatch_throwsApiException() {
        CustomerCreditOpeningBalance opening = new CustomerCreditOpeningBalance();
        opening.setId(11L);
        opening.setCustomer(customer);
        opening.setRemainingAmount(new BigDecimal("50.00"));
        when(openingBalanceRepository.findByCustomerIdAndRemainingAmountGreaterThanOrderByCreatedAtAsc(
                1L, BigDecimal.ZERO))
                .thenReturn(List.of(opening));
        when(saleRepository.findByCustomerIdAndStatusOrderByCreditDueAtAscCreatedAtAsc(1L, "CREDIT"))
                .thenReturn(List.of());
        when(paymentRepository.findByReferenceNumber("COLLECT-1-BAD-001"))
                .thenReturn(Optional.empty());

        CreditCollectionDtos.AllocationInput openingInput = new CreditCollectionDtos.AllocationInput();
        openingInput.setTargetType("OPENING_BALANCE");
        openingInput.setOpeningBalanceId(11L);
        openingInput.setAllocatedAmount(new BigDecimal("5.00"));

        CreditCollectionDtos.CollectRequest request = new CreditCollectionDtos.CollectRequest();
        request.setAmount(new BigDecimal("10.00"));
        request.setPaymentMethod("CASH");
        request.setIdempotencyKey("BAD-001");
        request.setAllocations(List.of(openingInput));

        ApiException exception = assertThrows(ApiException.class, () -> service.collect(1L, request));
        assertTrue(exception.getMessage().contains("Manual allocation total"));
    }

    @Test
    void collect_withManualAllocations_duplicateTarget_throwsApiException() {
        CustomerCreditOpeningBalance opening = new CustomerCreditOpeningBalance();
        opening.setId(11L);
        opening.setCustomer(customer);
        opening.setRemainingAmount(new BigDecimal("50.00"));
        when(openingBalanceRepository.findByCustomerIdAndRemainingAmountGreaterThanOrderByCreatedAtAsc(
                1L, BigDecimal.ZERO))
                .thenReturn(List.of(opening));
        when(saleRepository.findByCustomerIdAndStatusOrderByCreditDueAtAscCreatedAtAsc(1L, "CREDIT"))
                .thenReturn(List.of());
        when(paymentRepository.findByReferenceNumber("COLLECT-1-DUP-001"))
                .thenReturn(Optional.empty());

        CreditCollectionDtos.AllocationInput first = new CreditCollectionDtos.AllocationInput();
        first.setTargetType("OPENING_BALANCE");
        first.setOpeningBalanceId(11L);
        first.setAllocatedAmount(new BigDecimal("5.00"));

        CreditCollectionDtos.AllocationInput second = new CreditCollectionDtos.AllocationInput();
        second.setTargetType("OPENING_BALANCE");
        second.setOpeningBalanceId(11L);
        second.setAllocatedAmount(new BigDecimal("5.00"));

        CreditCollectionDtos.CollectRequest request = new CreditCollectionDtos.CollectRequest();
        request.setAmount(new BigDecimal("10.00"));
        request.setPaymentMethod("CASH");
        request.setIdempotencyKey("DUP-001");
        request.setAllocations(List.of(first, second));

        ApiException exception = assertThrows(ApiException.class, () -> service.collect(1L, request));
        assertTrue(exception.getMessage().contains("Duplicate allocation target"));
    }

    @Test
    void collect_withManualAllocations_exceedsOutstanding_throwsApiException() {
        Sale creditSale = new Sale();
        creditSale.setId(21L);
        creditSale.setCustomer(customer);
        creditSale.setStatus("CREDIT");
        creditSale.setGrandTotal(new BigDecimal("20.00"));
        creditSale.setPaidAmount(new BigDecimal("10.00"));
        when(openingBalanceRepository.findByCustomerIdAndRemainingAmountGreaterThanOrderByCreatedAtAsc(
                1L, BigDecimal.ZERO))
                .thenReturn(List.of());
        when(saleRepository.findByCustomerIdAndStatusOrderByCreditDueAtAscCreatedAtAsc(1L, "CREDIT"))
                .thenReturn(List.of(creditSale));
        when(paymentRepository.findByReferenceNumber("COLLECT-1-EXCESS-001"))
                .thenReturn(Optional.empty());

        CreditCollectionDtos.AllocationInput saleInput = new CreditCollectionDtos.AllocationInput();
        saleInput.setTargetType("SALE");
        saleInput.setSaleId(21L);
        saleInput.setAllocatedAmount(new BigDecimal("15.00"));

        CreditCollectionDtos.CollectRequest request = new CreditCollectionDtos.CollectRequest();
        request.setAmount(new BigDecimal("15.00"));
        request.setPaymentMethod("CASH");
        request.setIdempotencyKey("EXCESS-001");
        request.setAllocations(List.of(saleInput));

        ApiException exception = assertThrows(ApiException.class, () -> service.collect(1L, request));
        assertTrue(exception.getMessage().contains("Allocation exceeds outstanding amount"));
    }

    @Test
    void createOpeningBalance_whenOneAlreadyExists_throwsApiException() {
        when(openingBalanceRepository.existsByCustomerId(1L)).thenReturn(true);

        com.kaknnea.pos.dto.CustomerDtos.OpeningBalanceRequest request =
                new com.kaknnea.pos.dto.CustomerDtos.OpeningBalanceRequest();
        request.setAmount(new BigDecimal("25.00"));
        request.setNote("Second opening balance");

        ApiException exception = assertThrows(ApiException.class, () -> service.createOpeningBalance(1L, request));
        assertTrue(exception.getMessage().contains("Opening balance already exists"));
        verify(openingBalanceRepository, never()).save(any(CustomerCreditOpeningBalance.class));
    }

    @Test
    void createAdjustment_requiresReason() {
        CreditCollectionDtos.AdjustmentRequest request = new CreditCollectionDtos.AdjustmentRequest();
        request.setType("DEBIT_NOTE");
        request.setAmount(new BigDecimal("25.00"));
        request.setReason("  ");

        ApiException exception = assertThrows(ApiException.class, () -> service.createAdjustment(1L, request));
        assertTrue(exception.getMessage().contains("reason is required"));
    }

    @Test
    void createCreditNote_cannotExceedOutstandingBalance() {
        CreditCollectionDtos.AdjustmentRequest request = new CreditCollectionDtos.AdjustmentRequest();
        request.setType("CREDIT_NOTE");
        request.setAmount(new BigDecimal("100.00"));
        request.setReason("Over-credit");

        ApiException exception = assertThrows(ApiException.class, () -> service.createAdjustment(1L, request));
        assertTrue(exception.getMessage().contains("cannot exceed"));
    }

    // ── store attribution of a customer-level collection ────────────────

    private static Store storeOf(long id) {
        Store store = new Store();
        store.setId(id);
        return store;
    }

    private static Shift shiftOf(long id, Store store, Register register) {
        Shift shift = new Shift();
        shift.setId(id);
        shift.setStatus("OPEN");
        shift.setStore(store);
        shift.setRegister(register);
        return shift;
    }

    private static Register registerOf(long id, Store store) {
        Register register = new Register();
        ReflectionTestUtils.setField(register, "id", id);
        register.setStore(store);
        return register;
    }

    /** A 10.00 card collection on credit sale 22, as "tester", whose only open shift is {@code operatorShift} (or none). */
    private Payment collectAs(Shift operatorShift) {
        Sale creditSale = new Sale();
        creditSale.setId(22L);
        creditSale.setCustomer(customer);
        creditSale.setSaleNumber("INV-22");
        creditSale.setStatus("CREDIT");
        creditSale.setGrandTotal(new BigDecimal("50.00"));
        creditSale.setPaidAmount(new BigDecimal("40.00"));
        when(paymentRepository.findByReferenceNumber("COLLECT-1-STORE-001")).thenReturn(Optional.empty());
        when(openingBalanceRepository.findByCustomerIdAndRemainingAmountGreaterThanOrderByCreatedAtAsc(
                1L, BigDecimal.ZERO)).thenReturn(List.of());
        when(saleRepository.findByCustomerIdAndStatusOrderByCreditDueAtAscCreatedAtAsc(1L, "CREDIT"))
                .thenReturn(List.of(creditSale));
        when(saleRepository.findByIdForUpdate(22L)).thenReturn(Optional.of(creditSale));
        when(paymentRepository.save(any(Payment.class))).thenAnswer(invocation -> {
            Payment saved = invocation.getArgument(0);
            saved.setId(800L);
            return saved;
        });
        // several stores exist: a first-store fallback would have something to pick
        lenient().when(storeRepository.findAll()).thenReturn(List.of(storeOf(1L), storeOf(2L)));

        CreditCollectionDtos.AllocationInput saleInput = new CreditCollectionDtos.AllocationInput();
        saleInput.setTargetType("SALE");
        saleInput.setSaleId(22L);
        saleInput.setAllocatedAmount(new BigDecimal("10.00"));
        CreditCollectionDtos.CollectRequest request = new CreditCollectionDtos.CollectRequest();
        request.setAmount(new BigDecimal("10.00"));
        request.setPaymentMethod("CARD"); // no drawer event, so no cash-event wiring is needed here
        request.setIdempotencyKey("STORE-001");
        request.setAllocations(List.of(saleInput));

        try (MockedStatic<SecurityUtil> sec = mockStatic(SecurityUtil.class)) {
            sec.when(SecurityUtil::currentUsername).thenReturn("tester");
            User operator = new User();
            operator.setId(7L);
            when(userRepository.findByEmail("tester")).thenReturn(Optional.of(operator));
            if (operatorShift != null) {
                when(shiftRepository.findByOpenedByIdAndStatus(7L, "OPEN")).thenReturn(List.of(operatorShift));
                when(shiftRepository.lockStatusById(operatorShift.getId())).thenReturn("OPEN");
            }
            service.collect(1L, request);
        }

        ArgumentCaptor<Payment> captor = ArgumentCaptor.forClass(Payment.class);
        verify(paymentRepository).save(captor.capture());
        verify(storeRepository, never()).findAll();
        // the collection itself is unchanged by where it is booked
        assertEquals("PAID", creditSale.getStatus());
        verify(transactionRepository).save(any(com.kaknnea.pos.domain.Transaction.class));
        verify(allocationRepository).save(any(com.kaknnea.pos.domain.CustomerCreditAllocation.class));
        return captor.getValue();
    }

    @Test
    void collect_bookedToTheReceivingShiftsStore_andNeverAFirstStore() {
        Store shiftStore = storeOf(2L);

        Payment payment = collectAs(shiftOf(70L, shiftStore, registerOf(4L, storeOf(1L))));

        assertSame(shiftStore, payment.getStore(), "the shift's own store wins over its register's");
        assertEquals(70L, payment.getShift().getId());
    }

    @Test
    void collect_whenTheShiftHasNoStore_isBookedToItsRegistersStore() {
        Store registerStore = storeOf(2L);

        Payment payment = collectAs(shiftOf(70L, null, registerOf(4L, registerStore)));

        assertSame(registerStore, payment.getStore());
    }

    @Test
    void collect_whenNeitherShiftNorRegisterHasAStore_leavesTheStoreNull_inAMultiStoreInstall() {
        Payment payment = collectAs(shiftOf(70L, null, null));

        assertNull(payment.getStore(), "an unknown store stays null, never the first of the two stores");
        assertEquals(70L, payment.getShift().getId());
    }

    @Test
    void collect_whenAShiftHasARegisterWithoutAStore_leavesTheStoreNull() {
        Payment payment = collectAs(shiftOf(70L, null, registerOf(4L, null)));

        assertNull(payment.getStore());
    }

    @Test
    void collect_withNoShiftWhereNoneIsRequired_leavesTheStoreNull() {
        // setUp(): require_shift_for_sales is OFF, and the caller has no open shift
        Payment payment = collectAs(null);

        assertNull(payment.getShift());
        assertNull(payment.getStore(), "no shift and no reliable store: null, not an arbitrary store");
    }

    @Test
    void collect_whenAShiftIsRequiredAndNoneIsOpen_isRejectedWithoutAnyWrite() {
        com.kaknnea.pos.domain.BusinessSettings required = new com.kaknnea.pos.domain.BusinessSettings();
        required.setRequireShiftForSales(true);
        lenient().when(businessSettingsRepository.findFirstByOrderByIdAsc()).thenReturn(Optional.of(required));
        lenient().when(storeRepository.findAll()).thenReturn(List.of(storeOf(1L), storeOf(2L)));
        CreditCollectionDtos.CollectRequest request = new CreditCollectionDtos.CollectRequest();
        request.setAmount(new BigDecimal("10.00"));
        request.setPaymentMethod("CARD");
        request.setIdempotencyKey("STORE-002");

        try (MockedStatic<SecurityUtil> sec = mockStatic(SecurityUtil.class)) {
            sec.when(SecurityUtil::currentUsername).thenReturn("tester");
            User operator = new User();
            operator.setId(7L);
            when(userRepository.findByEmail("tester")).thenReturn(Optional.of(operator));
            when(shiftRepository.findByOpenedByIdAndStatus(7L, "OPEN")).thenReturn(List.of());

            ApiException e = assertThrows(ApiException.class, () -> service.collect(1L, request));

            assertEquals("Open a shift before collecting customer payments", e.getMessage());
        }
        verify(paymentRepository, never()).save(any(Payment.class));
        verifyNoInteractions(transactionRepository, allocationRepository, saleRepository, openingBalanceRepository);
        verify(storeRepository, never()).findAll();
    }
}
