package com.kaknnea.pos.service;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyLong;
import static org.mockito.Mockito.doThrow;
import static org.mockito.Mockito.inOrder;
import static org.mockito.Mockito.lenient;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.reset;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;

import com.kaknnea.pos.domain.BusinessSettings;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.RestaurantTable;
import com.kaknnea.pos.domain.Sale;
import com.kaknnea.pos.domain.SaleLine;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.dto.SaleDtos;
import com.kaknnea.pos.exception.ApiException;
import java.math.BigDecimal;
import java.util.ArrayList;
import java.util.Optional;
import org.mockito.InOrder;
import com.kaknnea.pos.repository.BusinessSettingsRepository;
import com.kaknnea.pos.repository.CurrencySettingRepository;
import com.kaknnea.pos.repository.CustomerCreditAccountRepository;
import com.kaknnea.pos.repository.CustomerCreditAllocationRepository;
import com.kaknnea.pos.repository.CustomerRepository;
import com.kaknnea.pos.repository.PaymentRepository;
import com.kaknnea.pos.repository.ProductRepository;
import com.kaknnea.pos.repository.SaleDiscountRepository;
import com.kaknnea.pos.repository.SaleRepository;
import com.kaknnea.pos.repository.ShiftRepository;
import com.kaknnea.pos.repository.StockItemRepository;
import com.kaknnea.pos.repository.StockMovementRepository;
import com.kaknnea.pos.repository.StoreRepository;
import com.kaknnea.pos.repository.TableRepository;
import com.kaknnea.pos.repository.UserRepository;
import java.util.List;
import java.util.Optional;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.security.crypto.password.PasswordEncoder;

/**
 * SUBMITTED -> ACCEPTED / SUBMITTED -> REJECTED — see
 * Sale.acceptanceStatus's doc comment for why this is deliberately
 * orthogonal to Sale.status (still HOLD throughout).
 */
@ExtendWith(MockitoExtension.class)
class SaleServiceAcceptanceTest {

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

        lenient().when(saleRepository.save(any(Sale.class))).thenAnswer(inv -> inv.getArgument(0));
    }

    @AfterEach
    void tearDown() {
        SecurityContextHolder.clearContext();
    }

    private void authenticateAs(String username) {
        SecurityContextHolder.getContext().setAuthentication(
                new UsernamePasswordAuthenticationToken(username, null, List.of()));
    }

    private Sale submittedOrder(String orderSource) {
        Sale sale = new Sale();
        sale.setId(1L);
        sale.setStatus("HOLD");
        sale.setOrderSource(orderSource);
        sale.setAcceptanceStatus("SUBMITTED");
        return sale;
    }

    // Mirrors KitchenTicketServiceTest's fixture style (product/line
    // helpers, a RestaurantTable with a tableNumber) — this is the
    // "customer/waiter order with real table + items + modifiers" shape
    // kitchen-ticket creation needs to be exercised meaningfully, unlike
    // submittedOrder(...) above which intentionally has no lines/table for
    // the plain acceptance-status tests that don't need them.
    private Product product(long id, String nameEn, String nameKm) {
        Product p = new Product();
        p.setId(id);
        p.setNameEn(nameEn);
        p.setNameKm(nameKm);
        return p;
    }

    private SaleLine line(Product product, String qty, String modifierSummary) {
        SaleLine line = new SaleLine();
        line.setProduct(product);
        line.setQuantity(new BigDecimal(qty));
        line.setModifierSummary(modifierSummary);
        return line;
    }

    private Sale submittedOrderWithLines(String orderSource) {
        Sale sale = submittedOrder(orderSource);
        sale.setSaleNumber("TKT-2026-00101");
        RestaurantTable table = new RestaurantTable();
        table.setId(5L);
        table.setTableNumber("T05");
        sale.setTable(table);
        List<SaleLine> lines = new ArrayList<>();
        lines.add(line(product(1L, "Iced Coffee", "កាហ្វេទឹកកក"), "2", "Size: Large"));
        sale.setLines(lines);
        return sale;
    }

    @Test
    void accept_submittedOrder_transitionsToAccepted() {
        Sale sale = submittedOrder("CUSTOMER");
        when(saleRepository.findById(1L)).thenReturn(Optional.of(sale));

        SaleDtos.SaleResponse response = service.accept(1L);

        assertEquals("ACCEPTED", response.getAcceptanceStatus());
        assertNotNull(response.getAcceptedAt());
        // Sale.status is untouched by acceptance — still the same ticket.
        assertEquals("HOLD", sale.getStatus());
        verify(broadcastService).broadcastOrderAccepted(sale);
    }

    @Test
    void accept_recordsTheAuthenticatedPosUser() {
        Sale sale = submittedOrder("CUSTOMER");
        when(saleRepository.findById(1L)).thenReturn(Optional.of(sale));
        User cashier = new User();
        cashier.setId(9L);
        cashier.setFullName("Sok Dara");
        authenticateAs("cashier@kaknnea.com");
        when(userRepository.findByEmail("cashier@kaknnea.com")).thenReturn(Optional.of(cashier));

        SaleDtos.SaleResponse response = service.accept(1L);

        assertEquals("Sok Dara", response.getAcceptedByName());
        assertEquals(cashier, sale.getAcceptedBy());
    }

    @Test
    void accept_withNoResolvableActor_stillTransitionsWithoutAttribution() {
        // No SecurityContext authentication set up (bare unit test) — the
        // action still succeeds, just without a recorded actor, per
        // "record who accepted... if the existing authentication system
        // supports it" rather than hard-failing the whole action.
        Sale sale = submittedOrder("CUSTOMER");
        when(saleRepository.findById(1L)).thenReturn(Optional.of(sale));

        SaleDtos.SaleResponse response = service.accept(1L);

        assertEquals("ACCEPTED", response.getAcceptanceStatus());
        assertNull(response.getAcceptedByName());
    }

    @Test
    void reject_submittedOrder_transitionsToRejected() {
        Sale sale = submittedOrder("CUSTOMER");
        when(saleRepository.findById(1L)).thenReturn(Optional.of(sale));

        SaleDtos.SaleResponse response = service.reject(1L);

        assertEquals("REJECTED", response.getAcceptanceStatus());
        assertNotNull(response.getRejectedAt());
        assertEquals("HOLD", sale.getStatus());
    }

    @Test
    void accept_preservesOrderSource() {
        Sale sale = submittedOrder("WAITER");
        when(saleRepository.findById(1L)).thenReturn(Optional.of(sale));

        SaleDtos.SaleResponse response = service.accept(1L);

        assertEquals("WAITER", response.getOrderSource());
    }

    @Test
    void accept_alreadyAccepted_throwsAndCannotDoubleAccept() {
        Sale sale = submittedOrder("CUSTOMER");
        sale.setAcceptanceStatus("ACCEPTED");
        when(saleRepository.findById(1L)).thenReturn(Optional.of(sale));

        ApiException ex = assertThrows(ApiException.class, () -> service.accept(1L));
        assertEquals("Cannot accept an order with acceptance status ACCEPTED", ex.getMessage());
    }

    @Test
    void reject_alreadyRejected_throws() {
        Sale sale = submittedOrder("CUSTOMER");
        sale.setAcceptanceStatus("REJECTED");
        when(saleRepository.findById(1L)).thenReturn(Optional.of(sale));

        assertThrows(ApiException.class, () -> service.reject(1L));
    }

    @Test
    void accept_alreadyRejected_throws() {
        Sale sale = submittedOrder("CUSTOMER");
        sale.setAcceptanceStatus("REJECTED");
        when(saleRepository.findById(1L)).thenReturn(Optional.of(sale));

        assertThrows(ApiException.class, () -> service.accept(1L));
    }

    @Test
    void accept_neverSubmitted_throwsClearError() {
        // A POS-staff-created ticket never went through the customer/waiter
        // submission flow — acceptanceStatus is null, not SUBMITTED.
        Sale sale = new Sale();
        sale.setId(1L);
        sale.setStatus("HOLD");
        sale.setOrderSource("POS");
        when(saleRepository.findById(1L)).thenReturn(Optional.of(sale));

        ApiException ex = assertThrows(ApiException.class, () -> service.accept(1L));
        assertEquals("Cannot accept an order with acceptance status NONE", ex.getMessage());
    }

    @Test
    void reject_saleNotFound_throws() {
        when(saleRepository.findById(99L)).thenReturn(Optional.empty());
        assertThrows(ApiException.class, () -> service.reject(99L));
    }

    /**
     * The automatic kitchen send is controlled by the business setting {@code kitchenSendEnabled}, which defaults to OFF
     * (see {@code SaleService.accept}). These tests exercise the send, so they switch it on explicitly.
     */
    private void kitchenSendingIs(boolean enabled) {
        BusinessSettings settings = new BusinessSettings();
        settings.setKitchenSendEnabled(enabled);
        when(businessSettingsRepository.findFirstByOrderByIdAsc()).thenReturn(Optional.of(settings));
    }

    @Test
    void accept_whenKitchenSendingIsOff_createsNoTicketButStillAcceptsAndBroadcasts() {
        Sale sale = submittedOrderWithLines("CUSTOMER");
        when(saleRepository.findById(1L)).thenReturn(Optional.of(sale));
        kitchenSendingIs(false);

        service.accept(1L);

        assertEquals("ACCEPTED", sale.getAcceptanceStatus());
        verifyNoInteractions(kitchenTicketService);
        verify(broadcastService).broadcastOrderAccepted(sale);
    }

    @Test
    void accept_whenNoSettingsRowExists_treatsKitchenSendingAsOff() {
        Sale sale = submittedOrderWithLines("CUSTOMER");
        when(saleRepository.findById(1L)).thenReturn(Optional.of(sale));
        when(businessSettingsRepository.findFirstByOrderByIdAsc()).thenReturn(Optional.empty());

        service.accept(1L);

        assertEquals("ACCEPTED", sale.getAcceptanceStatus());
        verifyNoInteractions(kitchenTicketService);
    }

    @Test
    void accept_createsExactlyOneKitchenTicket() {
        Sale sale = submittedOrderWithLines("CUSTOMER");
        when(saleRepository.findById(1L)).thenReturn(Optional.of(sale));
        kitchenSendingIs(true);

        service.accept(1L);

        verify(kitchenTicketService).create(1L);
    }

    @Test
    void accept_worksForBothCustomerAndWaiterOrders() {
        for (String orderSource : List.of("CUSTOMER", "WAITER")) {
            Sale sale = submittedOrderWithLines(orderSource);
            when(saleRepository.findById(1L)).thenReturn(Optional.of(sale));
            kitchenSendingIs(true);

            service.accept(1L);

            verify(kitchenTicketService).create(1L);
            reset(kitchenTicketService);
        }
    }

    @Test
    void reject_neverCreatesAKitchenTicket() {
        Sale sale = submittedOrderWithLines("CUSTOMER");
        when(saleRepository.findById(1L)).thenReturn(Optional.of(sale));

        service.reject(1L);

        verifyNoInteractions(kitchenTicketService);
    }

    @Test
    void accept_whenTicketCreationFails_propagatesAndNeverBroadcastsAccepted() {
        Sale sale = submittedOrderWithLines("CUSTOMER");
        when(saleRepository.findById(1L)).thenReturn(Optional.of(sale));
        kitchenSendingIs(true);
        doThrow(new ApiException("A kitchen ticket already exists for this order"))
                .when(kitchenTicketService).create(anyLong());

        assertThrows(ApiException.class, () -> service.accept(1L));

        // Ticket creation runs before the accept-broadcast specifically so a
        // failure here never leaves a phantom ORDER_ACCEPTED broadcast for
        // a transaction that (in the real, non-mocked Spring context) rolls
        // back — see accept()'s doc comment.
        verify(broadcastService, never()).broadcastOrderAccepted(any());
    }

    @Test
    void accept_callsKitchenTicketCreationBeforeBroadcastingAccepted() {
        Sale sale = submittedOrderWithLines("CUSTOMER");
        when(saleRepository.findById(1L)).thenReturn(Optional.of(sale));
        kitchenSendingIs(true);

        service.accept(1L);

        InOrder order = inOrder(kitchenTicketService, broadcastService);
        order.verify(kitchenTicketService).create(1L);
        order.verify(broadcastService).broadcastOrderAccepted(sale);
    }
}
