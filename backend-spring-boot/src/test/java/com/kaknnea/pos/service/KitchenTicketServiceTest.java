package com.kaknnea.pos.service;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyBoolean;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import com.kaknnea.pos.domain.KitchenTicket;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.RestaurantTable;
import com.kaknnea.pos.domain.Sale;
import com.kaknnea.pos.domain.SaleLine;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.dto.KitchenTicketDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.KitchenTicketRepository;
import com.kaknnea.pos.repository.SaleRepository;
import com.kaknnea.pos.repository.UserRepository;
import java.math.BigDecimal;
import java.util.ArrayList;
import java.util.List;
import java.util.Optional;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.data.domain.PageRequest;
import org.springframework.data.domain.SliceImpl;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.context.SecurityContextHolder;

@ExtendWith(MockitoExtension.class)
class KitchenTicketServiceTest {
    /** What the service passes for "no store filter" (no StoreScopeGuard in a plain unit test): the scoped queries behave like the old unscoped ones. */
    private static final java.util.Set<Long> NO_STORE_FILTER = java.util.Set.of(-1L);


    @Mock private KitchenTicketRepository kitchenTicketRepository;
    @Mock private SaleRepository saleRepository;
    @Mock private UserRepository userRepository;
    @Mock private QrOrderBroadcastService broadcastService;
    @Mock private SettingsService settingsService;

    private KitchenTicketService service;

    @BeforeEach
    void setUp() {
        service = new KitchenTicketService(kitchenTicketRepository, saleRepository, userRepository, broadcastService,
                settingsService);
    }

    @AfterEach
    void tearDown() {
        SecurityContextHolder.clearContext();
    }

    private Product product(long id, String nameEn, String nameKm) {
        Product p = new Product();
        p.setId(id);
        p.setNameEn(nameEn);
        p.setNameKm(nameKm);
        return p;
    }

    private SaleLine line(Product product, String qty, String modifierSummary, String note, String roundId) {
        SaleLine line = new SaleLine();
        line.setProduct(product);
        line.setQuantity(new BigDecimal(qty));
        line.setModifierSummary(modifierSummary);
        line.setLineNote(note);
        line.setRoundId(roundId);
        return line;
    }

    private Sale acceptedOrder() {
        Sale sale = new Sale();
        sale.setId(1L);
        sale.setSaleNumber("TKT-2026-00101");
        sale.setStatus("HOLD");
        sale.setOrderSource("CUSTOMER");
        sale.setAcceptanceStatus("ACCEPTED");
        RestaurantTable table = new RestaurantTable();
        table.setId(5L);
        table.setTableNumber("T05");
        sale.setTable(table);
        List<SaleLine> lines = new ArrayList<>();
        lines.add(line(product(1L, "Iced Coffee", "កាហ្វេទឹកកក"), "2", "Size: Large", "No sugar", "round-1"));
        lines.add(line(product(2L, "Fried Rice", "បាយឆា"), "1", null, null, "round-1"));
        sale.setLines(lines);
        return sale;
    }

    @Test
    void createForManualSend_refusesOutright_whileKitchenSendingIsOff() {
        when(settingsService.isKitchenSendEnabled()).thenReturn(false);

        ApiException ex = assertThrows(ApiException.class, () -> service.createForManualSend(1L));

        assertEquals("Kitchen sending is currently off", ex.getMessage());
        verify(saleRepository, never()).findById(any());
    }

    @Test
    void createForManualSend_delegatesToCreate_whileKitchenSendingIsOn() {
        when(settingsService.isKitchenSendEnabled()).thenReturn(true);
        Sale sale = acceptedOrder();
        when(saleRepository.findById(1L)).thenReturn(Optional.of(sale));
        when(kitchenTicketRepository.existsBySaleId(1L)).thenReturn(false);
        when(kitchenTicketRepository.save(any(KitchenTicket.class))).thenAnswer(inv -> {
            KitchenTicket t = inv.getArgument(0);
            t.setId(501L);
            return t;
        });

        KitchenTicketDtos.KitchenTicketResponse response = service.createForManualSend(1L);

        assertEquals(501L, response.getId());
    }

    @Test
    void create_acceptedOrderWithLines_createsTicketWithSnapshottedLines() {
        Sale sale = acceptedOrder();
        when(saleRepository.findById(1L)).thenReturn(Optional.of(sale));
        when(kitchenTicketRepository.existsBySaleId(1L)).thenReturn(false);
        when(kitchenTicketRepository.save(any(KitchenTicket.class))).thenAnswer(inv -> {
            KitchenTicket t = inv.getArgument(0);
            t.setId(500L);
            return t;
        });

        KitchenTicketDtos.KitchenTicketResponse response = service.create(1L);

        assertEquals(500L, response.getId());
        assertEquals(1L, response.getSaleId());
        assertEquals("TKT-2026-00101", response.getSaleNumber());
        assertEquals(5L, response.getTableId());
        assertEquals("T05", response.getTableNumber());
        assertEquals("CUSTOMER", response.getOrderSource());
        assertEquals("WAITING", response.getStatus());
        assertEquals(2, response.getLines().size());
        assertEquals("Iced Coffee", response.getLines().get(0).getProductNameEn());
        assertEquals(0, new BigDecimal("2").compareTo(response.getLines().get(0).getQuantity()));
        assertEquals("Size: Large", response.getLines().get(0).getModifierSummary());
        assertEquals("No sugar", response.getLines().get(0).getNote());
        assertEquals("round-1", response.getLines().get(0).getRoundId());
        verify(broadcastService).broadcastKitchenEvent(eq("KITCHEN_TICKET_CREATED"), any(KitchenTicket.class));
    }

    @Test
    void create_recordsTheAuthenticatedPosUser() {
        Sale sale = acceptedOrder();
        when(saleRepository.findById(1L)).thenReturn(Optional.of(sale));
        when(kitchenTicketRepository.existsBySaleId(1L)).thenReturn(false);
        when(kitchenTicketRepository.save(any(KitchenTicket.class))).thenAnswer(inv -> inv.getArgument(0));
        User cashier = new User();
        cashier.setId(9L);
        cashier.setFullName("Sok Dara");
        SecurityContextHolder.getContext().setAuthentication(
                new UsernamePasswordAuthenticationToken("cashier@kaknnea.com", null, List.of()));
        when(userRepository.findByEmail("cashier@kaknnea.com")).thenReturn(Optional.of(cashier));

        KitchenTicketDtos.KitchenTicketResponse response = service.create(1L);

        assertEquals("Sok Dara", response.getCreatedByName());
    }

    @Test
    void create_notAccepted_throwsClearError() {
        Sale sale = acceptedOrder();
        sale.setAcceptanceStatus("SUBMITTED");
        when(saleRepository.findById(1L)).thenReturn(Optional.of(sale));

        ApiException ex = assertThrows(ApiException.class, () -> service.create(1L));
        assertEquals("Cannot create a kitchen ticket for an order that is not accepted (status: SUBMITTED)", ex.getMessage());
    }

    @Test
    void create_neverSubmitted_posDirectOrder_stillCreatesTicket() {
        // A null acceptanceStatus means the order never entered the
        // waiter/QR review workflow — a POS-direct order — which is
        // "implicitly approved" (see DiningSessionService#billableSales),
        // so it must still be sendable to the kitchen.
        Sale sale = acceptedOrder();
        sale.setAcceptanceStatus(null);
        sale.setOrderSource("POS");
        when(saleRepository.findById(1L)).thenReturn(Optional.of(sale));
        when(kitchenTicketRepository.existsBySaleId(1L)).thenReturn(false);
        when(kitchenTicketRepository.save(any(KitchenTicket.class))).thenAnswer(inv -> {
            KitchenTicket t = inv.getArgument(0);
            t.setId(500L);
            return t;
        });

        KitchenTicketDtos.KitchenTicketResponse response = service.create(1L);

        assertEquals(500L, response.getId());
        assertEquals("WAITING", response.getStatus());
    }

    @Test
    void create_rejectedOrder_throwsClearError() {
        Sale sale = acceptedOrder();
        sale.setAcceptanceStatus("REJECTED");
        when(saleRepository.findById(1L)).thenReturn(Optional.of(sale));

        ApiException ex = assertThrows(ApiException.class, () -> service.create(1L));
        assertEquals("Cannot create a kitchen ticket for an order that is not accepted (status: REJECTED)", ex.getMessage());
    }

    @Test
    void create_duplicateForSameOrder_rejected() {
        Sale sale = acceptedOrder();
        when(saleRepository.findById(1L)).thenReturn(Optional.of(sale));
        when(kitchenTicketRepository.existsBySaleId(1L)).thenReturn(true);

        ApiException ex = assertThrows(ApiException.class, () -> service.create(1L));
        assertEquals("A kitchen ticket already exists for this order", ex.getMessage());
    }

    @Test
    void create_noItems_rejected() {
        Sale sale = acceptedOrder();
        sale.setLines(new ArrayList<>());
        when(saleRepository.findById(1L)).thenReturn(Optional.of(sale));
        when(kitchenTicketRepository.existsBySaleId(1L)).thenReturn(false);

        assertThrows(ApiException.class, () -> service.create(1L));
    }

    @Test
    void create_saleNotFound_throws() {
        when(saleRepository.findById(99L)).thenReturn(Optional.empty());
        assertThrows(ApiException.class, () -> service.create(99L));
    }

    @Test
    void getBySaleId_noTicketYet_returnsNull() {
        when(kitchenTicketRepository.findBySaleId(1L)).thenReturn(Optional.empty());
        assertNull(service.getBySaleId(1L));
    }

    // ── Status flow: WAITING -> COOKING -> FINISHED, or WAITING/COOKING -> CANCELLED ──

    private KitchenTicket ticket(long id, String status) {
        KitchenTicket ticket = new KitchenTicket();
        ticket.setId(id);
        ticket.setSale(acceptedOrder());
        ticket.setStatus(status);
        return ticket;
    }

    @Test
    void getById_returnsCurrentStatus() {
        when(kitchenTicketRepository.findById(500L)).thenReturn(Optional.of(ticket(500L, "COOKING")));
        assertEquals("COOKING", service.getById(500L).getStatus());
    }

    @Test
    void getById_notFound_throws() {
        when(kitchenTicketRepository.findById(999L)).thenReturn(Optional.empty());
        assertThrows(ApiException.class, () -> service.getById(999L));
    }

    @Test
    void startCooking_fromWaiting_transitionsAndStampsTimestamp() {
        KitchenTicket ticket = ticket(500L, "WAITING");
        when(kitchenTicketRepository.findById(500L)).thenReturn(Optional.of(ticket));
        when(kitchenTicketRepository.save(any(KitchenTicket.class))).thenAnswer(inv -> inv.getArgument(0));

        KitchenTicketDtos.KitchenTicketResponse response = service.startCooking(500L);

        assertEquals("COOKING", response.getStatus());
        assertNotNull(response.getCookingStartedAt());
        verify(broadcastService).broadcastKitchenEvent(eq("KITCHEN_STATUS_CHANGED"), eq(ticket));
    }

    @Test
    void startCooking_fromCooking_rejected() {
        when(kitchenTicketRepository.findById(500L)).thenReturn(Optional.of(ticket(500L, "COOKING")));
        assertThrows(ApiException.class, () -> service.startCooking(500L));
    }

    @Test
    void startCooking_fromFinished_rejected() {
        when(kitchenTicketRepository.findById(500L)).thenReturn(Optional.of(ticket(500L, "FINISHED")));
        assertThrows(ApiException.class, () -> service.startCooking(500L));
    }

    @Test
    void startCooking_fromCancelled_rejected() {
        when(kitchenTicketRepository.findById(500L)).thenReturn(Optional.of(ticket(500L, "CANCELLED")));
        assertThrows(ApiException.class, () -> service.startCooking(500L));
    }

    @Test
    void finish_fromCooking_transitionsAndStampsTimestamp() {
        KitchenTicket ticket = ticket(500L, "COOKING");
        when(kitchenTicketRepository.findById(500L)).thenReturn(Optional.of(ticket));
        when(kitchenTicketRepository.save(any(KitchenTicket.class))).thenAnswer(inv -> inv.getArgument(0));

        KitchenTicketDtos.KitchenTicketResponse response = service.finish(500L);

        assertEquals("FINISHED", response.getStatus());
        assertNotNull(response.getFinishedAt());
        verify(broadcastService).broadcastKitchenEvent(eq("KITCHEN_STATUS_CHANGED"), eq(ticket));
    }

    @Test
    void finish_fromWaiting_rejected_cannotSkipCooking() {
        when(kitchenTicketRepository.findById(500L)).thenReturn(Optional.of(ticket(500L, "WAITING")));
        assertThrows(ApiException.class, () -> service.finish(500L));
    }

    @Test
    void finish_fromFinished_rejected_cannotFinishTwice() {
        when(kitchenTicketRepository.findById(500L)).thenReturn(Optional.of(ticket(500L, "FINISHED")));
        assertThrows(ApiException.class, () -> service.finish(500L));
    }

    @Test
    void cancel_fromWaiting_transitionsAndStampsTimestamp() {
        KitchenTicket ticket = ticket(500L, "WAITING");
        when(kitchenTicketRepository.findById(500L)).thenReturn(Optional.of(ticket));
        when(kitchenTicketRepository.save(any(KitchenTicket.class))).thenAnswer(inv -> inv.getArgument(0));

        KitchenTicketDtos.KitchenTicketResponse response = service.cancel(500L);

        assertEquals("CANCELLED", response.getStatus());
        assertNotNull(response.getCancelledAt());
        verify(broadcastService).broadcastKitchenEvent(eq("KITCHEN_STATUS_CHANGED"), eq(ticket));
    }

    @Test
    void cancel_fromCooking_transitions() {
        KitchenTicket ticket = ticket(500L, "COOKING");
        when(kitchenTicketRepository.findById(500L)).thenReturn(Optional.of(ticket));
        when(kitchenTicketRepository.save(any(KitchenTicket.class))).thenAnswer(inv -> inv.getArgument(0));

        assertEquals("CANCELLED", service.cancel(500L).getStatus());
    }

    @Test
    void cancel_fromFinished_rejected() {
        when(kitchenTicketRepository.findById(500L)).thenReturn(Optional.of(ticket(500L, "FINISHED")));
        assertThrows(ApiException.class, () -> service.cancel(500L));
    }

    @Test
    void cancel_fromCancelled_rejected_cannotCancelTwice() {
        when(kitchenTicketRepository.findById(500L)).thenReturn(Optional.of(ticket(500L, "CANCELLED")));
        assertThrows(ApiException.class, () -> service.cancel(500L));
    }

    // ── Waiter-side delivery confirmation: FINISHED -> CUSTOMER_RECEIVED ──

    @Test
    void markCustomerReceived_fromFinished_transitionsAndStampsTimestamp() {
        KitchenTicket ticket = ticket(500L, "FINISHED");
        when(kitchenTicketRepository.findById(500L)).thenReturn(Optional.of(ticket));
        when(kitchenTicketRepository.save(any(KitchenTicket.class))).thenAnswer(inv -> inv.getArgument(0));

        KitchenTicketDtos.KitchenTicketResponse response = service.markCustomerReceived(500L);

        assertEquals("CUSTOMER_RECEIVED", response.getStatus());
        assertNotNull(response.getCustomerReceivedAt());
        verify(broadcastService).broadcastKitchenEvent(eq("KITCHEN_STATUS_CHANGED"), eq(ticket));
    }

    @Test
    void markCustomerReceived_fromWaiting_rejected_cannotSkipToDelivered() {
        when(kitchenTicketRepository.findById(500L)).thenReturn(Optional.of(ticket(500L, "WAITING")));
        assertThrows(ApiException.class, () -> service.markCustomerReceived(500L));
    }

    @Test
    void markCustomerReceived_fromCooking_rejected_notReadyYet() {
        when(kitchenTicketRepository.findById(500L)).thenReturn(Optional.of(ticket(500L, "COOKING")));
        assertThrows(ApiException.class, () -> service.markCustomerReceived(500L));
    }

    @Test
    void markCustomerReceived_calledTwice_rejectedOnSecondCall() {
        when(kitchenTicketRepository.findById(500L)).thenReturn(Optional.of(ticket(500L, "CUSTOMER_RECEIVED")));
        assertThrows(ApiException.class, () -> service.markCustomerReceived(500L));
    }

    // ── list: feeds the waiter app's ticket list ──

    @Test
    void list_defaultsToEveryNonCancelledStatus_whenNoFilterGiven() {
        when(kitchenTicketRepository.findScopedByStatusIn(
                eq(List.of("WAITING", "COOKING", "FINISHED", "CUSTOMER_RECEIVED")), eq(false), eq(NO_STORE_FILTER), eq(true)))
                .thenReturn(List.of(ticket(500L, "WAITING")));

        List<KitchenTicketDtos.KitchenTicketResponse> results = service.list(null);

        assertEquals(1, results.size());
        assertEquals("WAITING", results.get(0).getStatus());
    }

    @Test
    void list_withStatusFilter_passesItThrough() {
        when(kitchenTicketRepository.findScopedByStatusIn(eq(List.of("FINISHED")), eq(false), eq(NO_STORE_FILTER), eq(true)))
                .thenReturn(List.of(ticket(501L, "FINISHED")));

        List<KitchenTicketDtos.KitchenTicketResponse> results = service.list(List.of("FINISHED"));

        assertEquals(1, results.size());
        assertEquals(501L, results.get(0).getId());
    }

    @Test
    void list_withPage_asksTheRepositoryForThatPageOnly() {
        List<String> statuses = List.of("WAITING", "COOKING", "FINISHED", "CUSTOMER_RECEIVED");
        when(kitchenTicketRepository.findScopedPageByStatusIn(eq(statuses), eq(false), eq(NO_STORE_FILTER), eq(true), eq(PageRequest.of(2, 20))))
                .thenReturn(new SliceImpl<>(List.of(ticket(510L, "WAITING"), ticket(511L, "COOKING"))));

        List<KitchenTicketDtos.KitchenTicketResponse> results = service.list(null, 2, 20);

        assertEquals(List.of(510L, 511L), results.stream().map(KitchenTicketDtos.KitchenTicketResponse::getId).toList());
        verify(kitchenTicketRepository, never()).findScopedByStatusIn(any(), anyBoolean(), any(), anyBoolean());
    }

    @Test
    void list_withPageAndStatusFilter_passesBothThrough() {
        when(kitchenTicketRepository.findScopedPageByStatusIn(eq(List.of("CUSTOMER_RECEIVED")), eq(false), eq(NO_STORE_FILTER), eq(true), eq(PageRequest.of(0, 24))))
                .thenReturn(new SliceImpl<>(List.of(ticket(520L, "CUSTOMER_RECEIVED"))));

        List<KitchenTicketDtos.KitchenTicketResponse> results =
                service.list(List.of("CUSTOMER_RECEIVED"), 0, 24);

        assertEquals(1, results.size());
        assertEquals("CUSTOMER_RECEIVED", results.get(0).getStatus());
    }

    @Test
    void list_withSizeButNoPage_startsAtThePageZero() {
        when(kitchenTicketRepository.findScopedPageByStatusIn(any(), eq(false), any(), eq(true), eq(PageRequest.of(0, 5))))
                .thenReturn(new SliceImpl<>(List.of()));

        assertEquals(0, service.list(null, null, 5).size());
    }

    @Test
    void list_withPageButNoSize_usesTheDefaultPageSize() {
        when(kitchenTicketRepository.findScopedPageByStatusIn(any(), eq(false), any(), eq(true), eq(PageRequest.of(1, 20))))
                .thenReturn(new SliceImpl<>(List.of()));

        assertEquals(0, service.list(null, 1, null).size());
    }

    @Test
    void list_withAbsurdPageAndSize_isClamped() {
        when(kitchenTicketRepository.findScopedPageByStatusIn(any(), eq(false), any(), eq(true), eq(PageRequest.of(0, 500))))
                .thenReturn(new SliceImpl<>(List.of()));
        when(kitchenTicketRepository.findScopedPageByStatusIn(any(), eq(false), any(), eq(true), eq(PageRequest.of(0, 1))))
                .thenReturn(new SliceImpl<>(List.of()));

        assertEquals(0, service.list(null, -3, 100000).size());
        assertEquals(0, service.list(null, 0, 0).size());
    }
}
