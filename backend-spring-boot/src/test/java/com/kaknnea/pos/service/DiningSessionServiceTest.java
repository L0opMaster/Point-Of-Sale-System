package com.kaknnea.pos.service;

import com.kaknnea.pos.domain.DiningSession;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.RestaurantTable;
import com.kaknnea.pos.domain.Sale;
import com.kaknnea.pos.domain.SaleLine;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.dto.DiningSessionDtos;
import com.kaknnea.pos.dto.KitchenTicketDtos;
import com.kaknnea.pos.dto.SettingsDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.DiningSessionRepository;
import com.kaknnea.pos.repository.KitchenTicketRepository;
import com.kaknnea.pos.repository.SaleRepository;
import com.kaknnea.pos.repository.TableRepository;
import java.math.BigDecimal;
import java.util.List;
import java.util.Optional;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertSame;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.lenient;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

@ExtendWith(MockitoExtension.class)
class DiningSessionServiceTest {

    @Mock
    private DiningSessionRepository diningSessionRepository;
    @Mock
    private SaleRepository saleRepository;
    @Mock
    private SettingsService settingsService;
    @Mock
    private TableRepository tableRepository;
    @Mock
    private KitchenTicketRepository kitchenTicketRepository;
    @Mock
    private KitchenTicketService kitchenTicketService;

    private DiningSessionService service;

    @BeforeEach
    void setUp() {
        service = new DiningSessionService(diningSessionRepository, saleRepository, settingsService, tableRepository,
                kitchenTicketRepository, kitchenTicketService);
        // Matches the pre-toggle default (kitchen sending on) so the existing
        // sendUnsentOrdersToKitchen tests, which aren't about the toggle,
        // keep exercising the same behavior as before it existed.
        lenient().when(settingsService.isKitchenSendEnabled()).thenReturn(true);
    }

    private RestaurantTable table(long id) {
        RestaurantTable table = new RestaurantTable();
        table.setId(id);
        table.setTableNumber("T05");
        return table;
    }

    private void stubCurrency() {
        SettingsDtos.SettingsResponse settings = new SettingsDtos.SettingsResponse();
        settings.setCurrency("USD");
        when(settingsService.get()).thenReturn(settings);
    }

    private Product product(long id, String name) {
        Product product = new Product();
        product.setId(id);
        product.setNameEn(name);
        return product;
    }

    private SaleLine line(Product product, String quantity, String unitPrice, String lineTotal) {
        SaleLine line = new SaleLine();
        line.setProduct(product);
        line.setQuantity(new BigDecimal(quantity));
        line.setUnitPrice(new BigDecimal(unitPrice));
        line.setLineTotal(new BigDecimal(lineTotal));
        return line;
    }

    /** A HOLD sale with the given acceptance status (null for a POS-direct order), one line, and matching totals. */
    private Sale billableSale(long id, String saleNumber, String acceptanceStatus, SaleLine... lines) {
        Sale sale = new Sale();
        sale.setId(id);
        sale.setSaleNumber(saleNumber);
        sale.setStatus("HOLD");
        sale.setAcceptanceStatus(acceptanceStatus);
        BigDecimal total = BigDecimal.ZERO;
        for (SaleLine l : lines) {
            l.setSale(sale);
            sale.getLines().add(l);
            total = total.add(l.getLineTotal());
        }
        sale.setSubtotal(total);
        sale.setTaxAmount(BigDecimal.ZERO);
        sale.setGrandTotal(total);
        sale.setPaidAmount(BigDecimal.ZERO);
        return sale;
    }

    @Test
    void getOrOpenActiveSession_opensNewSession_whenTableHasNoneOpen() {
        RestaurantTable table = table(5L);
        User cashier = new User();
        cashier.setId(1L);
        when(diningSessionRepository.findFirstByTableIdAndStatusOrderByIdDesc(5L, "OPEN"))
                .thenReturn(Optional.empty());
        when(diningSessionRepository.save(any(DiningSession.class))).thenAnswer(inv -> {
            DiningSession s = inv.getArgument(0);
            s.setId(42L);
            return s;
        });

        DiningSession session = service.getOrOpenActiveSession(table, cashier);

        assertEquals(42L, session.getId());
        assertEquals("OPEN", session.getStatus());
        assertSame(table, session.getTable());
        assertSame(cashier, session.getOpenedBy());
        assertNotNull(session.getOpenedAt());
    }

    @Test
    void getOrOpenActiveSession_reusesExistingOpenSession_ratherThanCreatingNew() {
        RestaurantTable table = table(5L);
        DiningSession existing = new DiningSession();
        existing.setId(7L);
        existing.setTable(table);
        existing.setStatus("OPEN");
        when(diningSessionRepository.findFirstByTableIdAndStatusOrderByIdDesc(5L, "OPEN"))
                .thenReturn(Optional.of(existing));

        DiningSession session = service.getOrOpenActiveSession(table, null);

        assertSame(existing, session);
        verify(diningSessionRepository, never()).save(any(DiningSession.class));
    }

    @Test
    void closeSession_transitionsOpenToClosed() {
        stubCurrency();
        DiningSession session = new DiningSession();
        session.setId(7L);
        session.setTable(table(5L));
        session.setStatus("OPEN");
        when(diningSessionRepository.findById(7L)).thenReturn(Optional.of(session));
        when(diningSessionRepository.saveAndFlush(any(DiningSession.class))).thenAnswer(inv -> inv.getArgument(0));
        when(saleRepository.findByDiningSessionIdOrderByIdAsc(7L)).thenReturn(List.of());

        DiningSessionDtos.DiningSessionResponse response = service.closeSession(7L);

        assertEquals("CLOSED", response.getStatus());
        assertNotNull(session.getClosedAt());
    }

    @Test
    void closeSession_alreadyClosed_throws() {
        DiningSession session = new DiningSession();
        session.setId(7L);
        session.setStatus("CLOSED");
        when(diningSessionRepository.findById(7L)).thenReturn(Optional.of(session));

        assertThrows(ApiException.class, () -> service.closeSession(7L));
        verify(diningSessionRepository, never()).save(any(DiningSession.class));
        verify(diningSessionRepository, never()).saveAndFlush(any(DiningSession.class));
    }

    @Test
    void closeSession_notFound_throws() {
        when(diningSessionRepository.findById(99L)).thenReturn(Optional.empty());
        assertThrows(ApiException.class, () -> service.closeSession(99L));
    }

    @Test
    void closeSession_freesOccupiedTable_whenNoActiveSaleClaimsItAnymore() {
        stubCurrency();
        RestaurantTable table = table(5L);
        table.setStatus("OCCUPIED");
        DiningSession session = new DiningSession();
        session.setId(7L);
        session.setTable(table);
        session.setStatus("OPEN");
        when(diningSessionRepository.findById(7L)).thenReturn(Optional.of(session));
        when(diningSessionRepository.saveAndFlush(any(DiningSession.class))).thenAnswer(inv -> inv.getArgument(0));
        when(saleRepository.findByDiningSessionIdOrderByIdAsc(7L)).thenReturn(List.of());
        // No Sale (HOLD/IN_PROGRESS/DRAFT) still claims table 5 once this session closes.
        when(saleRepository.countActiveByTableIdExcluding(5L, null)).thenReturn(0L);

        service.closeSession(7L);

        assertEquals("AVAILABLE", table.getStatus());
        verify(saleRepository).countActiveByTableIdExcluding(5L, null);
    }

    @Test
    void closeSession_leavesTableAlone_whenAnActiveSaleStillClaimsIt() {
        // The exact bug this guards against: a Sale left IN_PROGRESS (e.g. a
        // held ticket resumed into a cashier's cart and then abandoned — see
        // HeldTicketNotifier.restoreTicket, frontend) has no OPEN session of
        // its own once every OTHER sale on the table gets settled and this
        // session closes (billableSales() only counts HOLD as "still owed",
        // so the orphaned IN_PROGRESS sale never blocks that). The table
        // must stay OCCUPIED as long as ANY Sale (not just an open session)
        // still references it — otherwise the table picker shows it as free
        // while the Held Ticket create path still rejects it as in-use.
        stubCurrency();
        RestaurantTable table = table(5L);
        table.setStatus("OCCUPIED");
        DiningSession session = new DiningSession();
        session.setId(7L);
        session.setTable(table);
        session.setStatus("OPEN");
        when(diningSessionRepository.findById(7L)).thenReturn(Optional.of(session));
        when(diningSessionRepository.saveAndFlush(any(DiningSession.class))).thenAnswer(inv -> inv.getArgument(0));
        when(saleRepository.findByDiningSessionIdOrderByIdAsc(7L)).thenReturn(List.of());
        when(saleRepository.countActiveByTableIdExcluding(5L, null)).thenReturn(1L);

        service.closeSession(7L);

        assertEquals("OCCUPIED", table.getStatus());
    }

    @Test
    void closeSession_doesNotOverrideReservedOrOutOfOrderTable() {
        // freeTableIfNoOtherOpenSession only ever flips OCCUPIED -> AVAILABLE
        // — RESERVED/OUT_OF_ORDER stay staff-manual-only, same convention as
        // HeldTicketService#freeTableIfUnused.
        stubCurrency();
        RestaurantTable table = table(5L);
        table.setStatus("RESERVED");
        DiningSession session = new DiningSession();
        session.setId(7L);
        session.setTable(table);
        session.setStatus("OPEN");
        when(diningSessionRepository.findById(7L)).thenReturn(Optional.of(session));
        when(diningSessionRepository.saveAndFlush(any(DiningSession.class))).thenAnswer(inv -> inv.getArgument(0));
        when(saleRepository.findByDiningSessionIdOrderByIdAsc(7L)).thenReturn(List.of());

        service.closeSession(7L);

        assertEquals("RESERVED", table.getStatus());
        verify(diningSessionRepository, never()).findFirstByTableIdAndStatusOrderByIdDesc(5L, "OPEN");
    }

    @Test
    void getOrOpenActiveSession_locksTableRow_beforeCheckingForExistingSession() {
        RestaurantTable table = table(5L);
        when(diningSessionRepository.findFirstByTableIdAndStatusOrderByIdDesc(5L, "OPEN"))
                .thenReturn(Optional.empty());
        when(diningSessionRepository.save(any(DiningSession.class))).thenAnswer(inv -> inv.getArgument(0));

        service.getOrOpenActiveSession(table, null);

        // The pessimistic lock must be acquired before the find-or-create
        // check runs, so a concurrent caller for the same table blocks here
        // instead of racing it — see this method's doc comment.
        verify(tableRepository).findByIdForUpdate(5L);
    }

    @Test
    void getActiveSessionResponse_noActiveSession_returnsNull() {
        when(diningSessionRepository.findFirstByTableIdAndStatusOrderByIdDesc(5L, "OPEN"))
                .thenReturn(Optional.empty());

        assertNull(service.getActiveSessionResponse(5L));
    }

    @Test
    void getActiveSessionResponse_includesOrdersForSession() {
        stubCurrency();
        RestaurantTable table = table(5L);
        DiningSession session = new DiningSession();
        session.setId(7L);
        session.setTable(table);
        session.setStatus("OPEN");
        when(diningSessionRepository.findFirstByTableIdAndStatusOrderByIdDesc(5L, "OPEN"))
                .thenReturn(Optional.of(session));

        Sale order1 = new Sale();
        order1.setId(101L);
        order1.setSaleNumber("TKT-101");
        order1.setStatus("HOLD");
        order1.setOrderSource("CUSTOMER");
        order1.setGrandTotal(BigDecimal.valueOf(14000));
        Sale order2 = new Sale();
        order2.setId(102L);
        order2.setSaleNumber("TKT-102");
        order2.setStatus("HOLD");
        order2.setOrderSource("POS");
        order2.setGrandTotal(BigDecimal.valueOf(5000));
        when(saleRepository.findByDiningSessionIdOrderByIdAsc(7L)).thenReturn(List.of(order1, order2));

        DiningSessionDtos.DiningSessionResponse response = service.getActiveSessionResponse(5L);

        assertEquals(7L, response.getId());
        assertEquals(5L, response.getTableId());
        assertEquals("T05", response.getTableNumber());
        assertNotNull(response.getTicketNumber());
        assertEquals("OPEN", response.getStatus());
        assertEquals(2, response.getOrders().size());
        assertEquals(101L, response.getOrders().get(0).getSaleId());
        assertEquals("CUSTOMER", response.getOrders().get(0).getOrderSource());
        assertEquals(102L, response.getOrders().get(1).getSaleId());
        assertEquals("POS", response.getOrders().get(1).getOrderSource());
    }

    // ── Open bill (Table 5 / orders 101-103 accumulate into one bill) ──

    @Test
    void openBill_combinesItemsFromMultipleAcceptedOrders_intoOneBill() {
        stubCurrency();
        Product coffee = product(1L, "Iced Coffee");
        Product cake = product(2L, "Cheesecake");
        Sale order101 = billableSale(101L, "TKT-101", "ACCEPTED",
                line(coffee, "2", "2.50", "5.00"));
        Sale order102 = billableSale(102L, "TKT-102", "ACCEPTED",
                line(cake, "1", "4.00", "4.00"));

        DiningSessionDtos.OpenBill bill = service.buildOpenBill(List.of(order101, order102));

        assertEquals(2, bill.getItems().size());
        assertEquals(101L, bill.getItems().get(0).getSaleId());
        assertEquals("Iced Coffee", bill.getItems().get(0).getProductNameEn());
        assertEquals(102L, bill.getItems().get(1).getSaleId());
        assertEquals("Cheesecake", bill.getItems().get(1).getProductNameEn());
        assertEquals(0, new BigDecimal("9.00").compareTo(bill.getGrandTotal()));
    }

    @Test
    void openBill_excludesOrdersStillAwaitingPosReview() {
        stubCurrency();
        // Order 103: submitted, not yet accepted — the guest hasn't been
        // told the kitchen will make it, so it isn't billed yet.
        Sale order101 = billableSale(101L, "TKT-101", "ACCEPTED",
                line(product(1L, "Iced Coffee"), "1", "2.50", "2.50"));
        Sale order103 = billableSale(103L, "TKT-103", "SUBMITTED",
                line(product(3L, "Extra Item"), "1", "9.00", "9.00"));

        DiningSessionDtos.OpenBill bill = service.buildOpenBill(List.of(order101, order103));

        assertEquals(1, bill.getItems().size());
        assertEquals(101L, bill.getItems().get(0).getSaleId());
        assertEquals(0, new BigDecimal("2.50").compareTo(bill.getGrandTotal()));
    }

    @Test
    void openBill_excludesRejectedOrders() {
        stubCurrency();
        Sale order103 = billableSale(103L, "TKT-103", "REJECTED",
                line(product(3L, "Extra Item"), "1", "9.00", "9.00"));

        DiningSessionDtos.OpenBill bill = service.buildOpenBill(List.of(order103));

        assertEquals(0, bill.getItems().size());
        assertEquals(0, BigDecimal.ZERO.compareTo(bill.getGrandTotal()));
    }

    @Test
    void openBill_excludesAlreadyPaidOrders_butTheyStayInOrderHistory() {
        stubCurrency();
        Sale order101 = billableSale(101L, "TKT-101", "ACCEPTED",
                line(product(1L, "Iced Coffee"), "1", "2.50", "2.50"));
        order101.setStatus("PAID");
        Sale order102 = billableSale(102L, "TKT-102", "ACCEPTED",
                line(product(2L, "Cheesecake"), "1", "4.00", "4.00"));

        DiningSessionDtos.OpenBill bill = service.buildOpenBill(List.of(order101, order102));

        assertEquals(1, bill.getItems().size());
        assertEquals(102L, bill.getItems().get(0).getSaleId());
        assertEquals(0, new BigDecimal("4.00").compareTo(bill.getGrandTotal()));
    }

    @Test
    void openBill_newlyAcceptedOrder_getsAddedAutomatically() {
        stubCurrency();
        Sale order101 = billableSale(101L, "TKT-101", "ACCEPTED",
                line(product(1L, "Iced Coffee"), "1", "2.50", "2.50"));
        Sale order102 = billableSale(102L, "TKT-102", "SUBMITTED",
                line(product(2L, "Cheesecake"), "1", "4.00", "4.00"));

        DiningSessionDtos.OpenBill before = service.buildOpenBill(List.of(order101, order102));
        assertEquals(1, before.getItems().size());
        assertEquals(0, new BigDecimal("2.50").compareTo(before.getGrandTotal()));

        // SaleService#accept flips this — buildOpenBill needs no separate
        // "add to bill" call, just a fresh read of current Sale state.
        order102.setAcceptanceStatus("ACCEPTED");

        DiningSessionDtos.OpenBill after = service.buildOpenBill(List.of(order101, order102));
        assertEquals(2, after.getItems().size());
        assertEquals(0, new BigDecimal("6.50").compareTo(after.getGrandTotal()));
    }

    @Test
    void openBill_computedTwiceForTheSameOrders_neverDuplicatesItems() {
        stubCurrency();
        Sale order101 = billableSale(101L, "TKT-101", "ACCEPTED",
                line(product(1L, "Iced Coffee"), "2", "2.50", "5.00"));

        // Simulates the same order being "processed" (re-read/re-rendered)
        // twice — e.g. the bill endpoint polled twice, or an accept retry
        // that SaleService#accept already rejects before it could change
        // anything — buildOpenBill itself never mutates state, so this
        // must yield byte-identical results both times, not accumulate.
        DiningSessionDtos.OpenBill first = service.buildOpenBill(List.of(order101));
        DiningSessionDtos.OpenBill second = service.buildOpenBill(List.of(order101));

        assertEquals(1, first.getItems().size());
        assertEquals(1, second.getItems().size());
        assertEquals(0, first.getGrandTotal().compareTo(second.getGrandTotal()));
    }

    // ── sendUnsentOrdersToKitchen: operates per-order, never resends the whole ticket ──

    private DiningSession session(long id) {
        DiningSession session = new DiningSession();
        session.setId(id);
        session.setTable(table(5L));
        session.setStatus("OPEN");
        return session;
    }

    private KitchenTicketDtos.KitchenTicketResponse ticketResponse(long saleId) {
        KitchenTicketDtos.KitchenTicketResponse response = new KitchenTicketDtos.KitchenTicketResponse();
        response.setSaleId(saleId);
        return response;
    }

    @Test
    void sendUnsentOrdersToKitchen_refusesOutright_whileKitchenSendingIsOff() {
        when(settingsService.isKitchenSendEnabled()).thenReturn(false);

        ApiException ex = assertThrows(ApiException.class, () -> service.sendUnsentOrdersToKitchen(7L));

        assertEquals("Kitchen sending is currently off", ex.getMessage());
        verify(diningSessionRepository, never()).findById(any());
    }

    @Test
    void sendUnsentOrdersToKitchen_sendsOnlyTheOrderWithNoKitchenTicketYet() {
        DiningSession session = session(7L);
        when(diningSessionRepository.findById(7L)).thenReturn(Optional.of(session));
        Sale order001 = billableSale(101L, "TKT-101", null, line(product(1L, "Fried Rice"), "1", "3.00", "3.00"));
        Sale order002 = billableSale(102L, "TKT-102", null, line(product(2L, "Chicken Wings"), "1", "5.00", "5.00"));
        when(saleRepository.findByDiningSessionIdOrderByIdAsc(7L)).thenReturn(List.of(order001, order002));
        when(kitchenTicketRepository.existsBySaleId(101L)).thenReturn(true); // already sent
        when(kitchenTicketRepository.existsBySaleId(102L)).thenReturn(false); // new / unsent
        when(kitchenTicketService.create(102L)).thenReturn(ticketResponse(102L));

        List<KitchenTicketDtos.KitchenTicketResponse> sent = service.sendUnsentOrdersToKitchen(7L);

        assertEquals(1, sent.size());
        assertEquals(102L, sent.get(0).getSaleId());
        verify(kitchenTicketService, never()).create(101L);
    }

    @Test
    void sendUnsentOrdersToKitchen_secondCall_isANoOp_onceEverythingIsSent() {
        DiningSession session = session(7L);
        when(diningSessionRepository.findById(7L)).thenReturn(Optional.of(session));
        Sale order = billableSale(101L, "TKT-101", null, line(product(1L, "Fried Rice"), "1", "3.00", "3.00"));
        when(saleRepository.findByDiningSessionIdOrderByIdAsc(7L)).thenReturn(List.of(order));
        when(kitchenTicketRepository.existsBySaleId(101L)).thenReturn(true);

        List<KitchenTicketDtos.KitchenTicketResponse> sent = service.sendUnsentOrdersToKitchen(7L);

        assertEquals(0, sent.size());
        verify(kitchenTicketService, never()).create(any(Long.class));
    }

    @Test
    void sendUnsentOrdersToKitchen_mixedSources_sendsOnlyUnsentOnes() {
        DiningSession session = session(7L);
        when(diningSessionRepository.findById(7L)).thenReturn(Optional.of(session));
        Sale waiterOrder = billableSale(101L, "TKT-101", null, line(product(1L, "A"), "1", "1.00", "1.00"));
        waiterOrder.setOrderSource("WAITER");
        Sale qrOrderSent = billableSale(102L, "TKT-102", "ACCEPTED", line(product(2L, "B"), "1", "1.00", "1.00"));
        qrOrderSent.setOrderSource("CUSTOMER");
        Sale posOrderUnsent = billableSale(103L, "TKT-103", null, line(product(3L, "C"), "1", "1.00", "1.00"));
        posOrderUnsent.setOrderSource("POS");
        Sale qrOrderUnsent = billableSale(104L, "TKT-104", "ACCEPTED", line(product(4L, "D"), "1", "1.00", "1.00"));
        qrOrderUnsent.setOrderSource("CUSTOMER");
        when(saleRepository.findByDiningSessionIdOrderByIdAsc(7L))
                .thenReturn(List.of(waiterOrder, qrOrderSent, posOrderUnsent, qrOrderUnsent));
        when(kitchenTicketRepository.existsBySaleId(101L)).thenReturn(true);
        when(kitchenTicketRepository.existsBySaleId(102L)).thenReturn(true);
        when(kitchenTicketRepository.existsBySaleId(103L)).thenReturn(false);
        when(kitchenTicketRepository.existsBySaleId(104L)).thenReturn(false);
        when(kitchenTicketService.create(103L)).thenReturn(ticketResponse(103L));
        when(kitchenTicketService.create(104L)).thenReturn(ticketResponse(104L));

        List<KitchenTicketDtos.KitchenTicketResponse> sent = service.sendUnsentOrdersToKitchen(7L);

        assertEquals(2, sent.size());
        assertEquals(103L, sent.get(0).getSaleId());
        assertEquals(104L, sent.get(1).getSaleId());
        verify(kitchenTicketService, never()).create(101L);
        verify(kitchenTicketService, never()).create(102L);
    }

    @Test
    void sendUnsentOrdersToKitchen_excludesSubmittedAndRejectedOrders() {
        DiningSession session = session(7L);
        when(diningSessionRepository.findById(7L)).thenReturn(Optional.of(session));
        Sale pendingReview = billableSale(101L, "TKT-101", "SUBMITTED", line(product(1L, "A"), "1", "1.00", "1.00"));
        Sale rejected = billableSale(102L, "TKT-102", "REJECTED", line(product(2L, "B"), "1", "1.00", "1.00"));
        when(saleRepository.findByDiningSessionIdOrderByIdAsc(7L)).thenReturn(List.of(pendingReview, rejected));

        List<KitchenTicketDtos.KitchenTicketResponse> sent = service.sendUnsentOrdersToKitchen(7L);

        assertEquals(0, sent.size());
        verify(kitchenTicketService, never()).create(any(Long.class));
    }

    @Test
    void sendUnsentOrdersToKitchen_oneOrderFailing_stillSendsTheRest() {
        DiningSession session = session(7L);
        when(diningSessionRepository.findById(7L)).thenReturn(Optional.of(session));
        Sale noLinesYet = billableSale(101L, "TKT-101", null); // no lines
        Sale ready = billableSale(102L, "TKT-102", null, line(product(2L, "B"), "1", "1.00", "1.00"));
        when(saleRepository.findByDiningSessionIdOrderByIdAsc(7L)).thenReturn(List.of(noLinesYet, ready));
        when(kitchenTicketRepository.existsBySaleId(101L)).thenReturn(false);
        when(kitchenTicketRepository.existsBySaleId(102L)).thenReturn(false);
        when(kitchenTicketService.create(101L)).thenThrow(new ApiException("Cannot create a kitchen ticket for an order with no items"));
        when(kitchenTicketService.create(102L)).thenReturn(ticketResponse(102L));

        List<KitchenTicketDtos.KitchenTicketResponse> sent = service.sendUnsentOrdersToKitchen(7L);

        assertEquals(1, sent.size());
        assertEquals(102L, sent.get(0).getSaleId());
    }

    // ── moveTable ──

    private RestaurantTable tableWithStatus(long id, String number, String status) {
        RestaurantTable t = table(id);
        t.setTableNumber(number);
        t.setStatus(status);
        return t;
    }

    private DiningSession openSessionOn(long sessionId, RestaurantTable table) {
        DiningSession session = new DiningSession();
        session.setId(sessionId);
        session.setTable(table);
        session.setStatus("OPEN");
        when(diningSessionRepository.findById(sessionId)).thenReturn(Optional.of(session));
        return session;
    }

    private Sale saleWithStatus(long id, String status, RestaurantTable table) {
        Sale sale = new Sale();
        sale.setId(id);
        sale.setStatus(status);
        sale.setTable(table);
        return sale;
    }

    private void stubLocks(RestaurantTable... tables) {
        for (RestaurantTable t : tables) {
            when(tableRepository.findByIdForUpdate(t.getId())).thenReturn(Optional.of(t));
        }
    }

    @Test
    void moveTable_movesSessionAndOpenOrders_freesOldTable_occupiesNewOne() {
        stubCurrency();
        RestaurantTable a1 = tableWithStatus(1L, "A1", "OCCUPIED");
        RestaurantTable a2 = tableWithStatus(2L, "A2", "AVAILABLE");
        DiningSession session = openSessionOn(7L, a1);
        Sale held = saleWithStatus(101L, "HOLD", a1);
        Sale paid = saleWithStatus(102L, "PAID", a1);
        stubLocks(a1, a2);
        when(diningSessionRepository.findFirstByTableIdAndStatusOrderByIdDesc(2L, "OPEN")).thenReturn(Optional.empty());
        when(saleRepository.countActiveByTableIdExcluding(2L, null)).thenReturn(0L);
        when(saleRepository.findByDiningSessionIdOrderByIdAsc(7L)).thenReturn(List.of(held, paid));
        when(saleRepository.countActiveByTableIdExcluding(1L, null)).thenReturn(0L);
        when(diningSessionRepository.saveAndFlush(any(DiningSession.class))).thenAnswer(inv -> inv.getArgument(0));

        DiningSessionDtos.DiningSessionResponse response = service.moveTable(7L, 2L);

        assertSame(a2, session.getTable());
        assertSame(a2, held.getTable(), "an open order follows the tab");
        assertSame(a1, paid.getTable(), "an already-paid order stays where it was served");
        assertEquals("AVAILABLE", a1.getStatus());
        assertEquals("OCCUPIED", a2.getStatus());
        assertEquals(2L, response.getTableId());
    }

    @Test
    void moveTable_targetOccupied_throwsAndChangesNothing() {
        RestaurantTable a1 = tableWithStatus(1L, "A1", "OCCUPIED");
        RestaurantTable a2 = tableWithStatus(2L, "A2", "OCCUPIED");
        DiningSession session = openSessionOn(7L, a1);
        stubLocks(a1, a2);

        ApiException e = assertThrows(ApiException.class, () -> service.moveTable(7L, 2L));

        assertEquals("Table A2 is already in use", e.getMessage());
        assertSame(a1, session.getTable());
        assertEquals("OCCUPIED", a1.getStatus());
        verify(diningSessionRepository, never()).saveAndFlush(any(DiningSession.class));
    }

    @Test
    void moveTable_targetHasAnOpenSession_throws() {
        RestaurantTable a1 = tableWithStatus(1L, "A1", "OCCUPIED");
        RestaurantTable a2 = tableWithStatus(2L, "A2", "AVAILABLE");
        openSessionOn(7L, a1);
        stubLocks(a1, a2);
        when(diningSessionRepository.findFirstByTableIdAndStatusOrderByIdDesc(2L, "OPEN"))
                .thenReturn(Optional.of(new DiningSession()));

        assertThrows(ApiException.class, () -> service.moveTable(7L, 2L));
        verify(diningSessionRepository, never()).saveAndFlush(any(DiningSession.class));
    }

    @Test
    void moveTable_targetClaimedByAnOpenOrder_throws() {
        RestaurantTable a1 = tableWithStatus(1L, "A1", "OCCUPIED");
        RestaurantTable a2 = tableWithStatus(2L, "A2", "AVAILABLE");
        openSessionOn(7L, a1);
        stubLocks(a1, a2);
        when(diningSessionRepository.findFirstByTableIdAndStatusOrderByIdDesc(2L, "OPEN")).thenReturn(Optional.empty());
        when(saleRepository.countActiveByTableIdExcluding(2L, null)).thenReturn(1L);

        assertThrows(ApiException.class, () -> service.moveTable(7L, 2L));
    }

    @Test
    void moveTable_targetReservedOrOutOfOrder_throws() {
        RestaurantTable a1 = tableWithStatus(1L, "A1", "OCCUPIED");
        RestaurantTable a2 = tableWithStatus(2L, "A2", "OUT_OF_ORDER");
        openSessionOn(7L, a1);
        stubLocks(a1, a2);
        when(diningSessionRepository.findFirstByTableIdAndStatusOrderByIdDesc(2L, "OPEN")).thenReturn(Optional.empty());
        when(saleRepository.countActiveByTableIdExcluding(2L, null)).thenReturn(0L);

        ApiException e = assertThrows(ApiException.class, () -> service.moveTable(7L, 2L));

        assertEquals("Table A2 is not available", e.getMessage());
    }

    @Test
    void moveTable_anOrderIsCheckedOutInACart_throws() {
        RestaurantTable a1 = tableWithStatus(1L, "A1", "OCCUPIED");
        RestaurantTable a2 = tableWithStatus(2L, "A2", "AVAILABLE");
        DiningSession session = openSessionOn(7L, a1);
        stubLocks(a1, a2);
        when(diningSessionRepository.findFirstByTableIdAndStatusOrderByIdDesc(2L, "OPEN")).thenReturn(Optional.empty());
        when(saleRepository.countActiveByTableIdExcluding(2L, null)).thenReturn(0L);
        Sale inCart = saleWithStatus(101L, "IN_PROGRESS", a1);
        when(saleRepository.findByDiningSessionIdOrderByIdAsc(7L)).thenReturn(List.of(inCart));

        assertThrows(ApiException.class, () -> service.moveTable(7L, 2L));

        assertSame(a1, session.getTable());
        assertSame(a1, inCart.getTable());
        assertEquals("AVAILABLE", a2.getStatus());
    }

    @Test
    void moveTable_toTheSameTable_throws() {
        RestaurantTable a1 = tableWithStatus(1L, "A1", "OCCUPIED");
        openSessionOn(7L, a1);

        assertThrows(ApiException.class, () -> service.moveTable(7L, 1L));
    }

    @Test
    void moveTable_closedSession_throws() {
        RestaurantTable a1 = tableWithStatus(1L, "A1", "OCCUPIED");
        DiningSession session = openSessionOn(7L, a1);
        session.setStatus("CLOSED");

        assertThrows(ApiException.class, () -> service.moveTable(7L, 2L));
    }
}
