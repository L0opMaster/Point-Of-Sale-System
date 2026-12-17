package com.kaknnea.pos.service;

import com.kaknnea.pos.domain.RestaurantTable;
import com.kaknnea.pos.domain.Sale;
import com.kaknnea.pos.domain.SaleLine;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.dto.HeldTicketDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.CurrencySettingRepository;
import com.kaknnea.pos.repository.PredefinedTicketRepository;
import com.kaknnea.pos.repository.CustomerRepository;
import com.kaknnea.pos.repository.ProductRepository;
import com.kaknnea.pos.repository.SaleRepository;
import com.kaknnea.pos.repository.ShiftRepository;
import com.kaknnea.pos.repository.TableRepository;
import com.kaknnea.pos.repository.TicketOperationLogRepository;
import com.kaknnea.pos.repository.UserRepository;
import com.fasterxml.jackson.databind.ObjectMapper;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.InjectMocks;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

import java.time.Instant;
import java.util.List;
import java.util.Optional;
import java.math.BigDecimal;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.Mockito.*;

@ExtendWith(MockitoExtension.class)
class HeldTicketServiceTest {

    @Mock
    private SaleRepository saleRepository;

    @Mock
    private ProductRepository productRepository;

    @Mock
    private CustomerRepository customerRepository;

    @Mock
    private ShiftRepository shiftRepository;

    @Mock
    private TableRepository tableRepository;

    @Mock
    private UserRepository userRepository;

    @Mock
    private PredefinedTicketRepository predefinedTicketRepository;

    @Mock
    private TicketOperationLogRepository ticketOperationLogRepository;

    @Mock
    private DiningSessionService diningSessionService;

    @Mock
    private CurrencySettingRepository currencySettingRepository;

    @Mock
    private SaleService saleService;

    @Mock
    private AuditService auditService;

    @Mock
    private com.kaknnea.pos.repository.BusinessSettingsRepository businessSettingsRepository;

    private ObjectMapper objectMapper = new ObjectMapper();

    @InjectMocks
    private HeldTicketService heldTicketService;

    /** The signed-in cashier of the tests that name a shift: the shift's opener, so the explicit shiftId is theirs to use. */
    private static final com.kaknnea.pos.domain.User CASHIER = cashier(7L);

    private static com.kaknnea.pos.domain.User cashier(long id) {
        com.kaknnea.pos.domain.User user = new com.kaknnea.pos.domain.User();
        user.setId(id);
        return user;
    }

    private static com.kaknnea.pos.domain.Store store(long id) {
        com.kaknnea.pos.domain.Store store = new com.kaknnea.pos.domain.Store();
        store.setId(id);
        return store;
    }

    private static com.kaknnea.pos.domain.Shift shift(long id, String status, com.kaknnea.pos.domain.User opener,
            com.kaknnea.pos.domain.Store store) {
        com.kaknnea.pos.domain.Shift shift = new com.kaknnea.pos.domain.Shift();
        shift.setId(id);
        shift.setStatus(status);
        shift.setOpenedBy(opener);
        shift.setStore(store);
        return shift;
    }

    /** An OPEN shift opened by {@link #CASHIER}. */
    private static com.kaknnea.pos.domain.Shift openShift() {
        return shift(123L, "OPEN", CASHIER, null);
    }

    @BeforeEach
    void setUp() {
        // Inject the ObjectMapper into the HeldTicketService
        heldTicketService.setObjectMapper(objectMapper);
        heldTicketService.setDefaultStaleTimeoutMinutes(30);
    }

    @Test
    void list_includesTableNameInResponse() {
        // Arrange: create a sale with an associated table
        RestaurantTable table = new RestaurantTable();
        table.setTableNumber("A1");
        Sale sale = new Sale();
        sale.setId(100L);
        sale.setStatus("HOLD");
        sale.setTable(table);

        when(saleRepository.findOpenTickets(any()))
                .thenReturn(List.of(sale));

        // Act
        List<HeldTicketDtos.HeldTicketResponse> rs = heldTicketService.list(null, null, null);

        // Assert
        assertEquals(1, rs.size());
        assertEquals("A1", rs.get(0).getTableName());
    }

    @Test
    void list_returnsCartAliasForLegacyClients() {
        Product product = new Product();
        product.setId(7L);
        product.setSku("SKU-7");
        product.setNameEn("Coffee");
        product.setNameKm("កាហ្វេ");
        product.setBarcode("BC7");

        SaleLine line = new SaleLine();
        line.setId(10L);
        line.setProduct(product);
        line.setQuantity(BigDecimal.valueOf(2));
        line.setUnitPrice(BigDecimal.valueOf(1.5));
        line.setLineDiscount(BigDecimal.ZERO);

        Sale sale = new Sale();
        sale.setId(101L);
        sale.setStatus("HOLD");
        sale.setLines(List.of(line));

        when(saleRepository.findOpenTickets(any())).thenReturn(List.of(sale));

        List<HeldTicketDtos.HeldTicketResponse> rs = heldTicketService.list(null, null, null);

        assertEquals(1, rs.size());
        assertNotNull(rs.get(0).getItems());
        assertNotNull(rs.get(0).getCart());
        assertEquals(rs.get(0).getItems().size(), rs.get(0).getCart().size());
        assertEquals("Coffee", rs.get(0).getCart().get(0).getProduct().getNameEn());
    }

    @Test
    void upsert_setsTable_onRequestWithTableName() {
        // Arrange
        HeldTicketDtos.UpsertRequest req = new HeldTicketDtos.UpsertRequest();
        req.setStatus("HOLD");
        req.setTableName("B2");
        // provide a cashier id to bypass current actor lookup
        req.setCashierId(99L);
        // also supply a shift id so we don't call getCurrentActor for shifts
        req.setShiftId(123L);
        when(shiftRepository.findById(123L)).thenReturn(Optional.of(openShift()));
        // empty item list required by validator
        req.setItems(List.of());

        RestaurantTable table = new RestaurantTable();
        table.setTableNumber("B2");
        when(tableRepository.findByTableNumber("B2"))
                .thenReturn(Optional.of(table));
        // stub cashier lookup
        when(userRepository.findById(99L)).thenReturn(Optional.of(new com.kaknnea.pos.domain.User()));

        when(saleRepository.save(any(Sale.class)))
                .thenAnswer(invocation -> {
                    Sale s = invocation.getArgument(0);
                    s.setId(55L);
                    return s;
                });

        // Act
        HeldTicketDtos.HeldTicketResponse resp;
        // security util is static; mock username and stub repository lookup so
        // logOperation does not fail
        try (var sec = org.mockito.Mockito.mockStatic(com.kaknnea.pos.util.SecurityUtil.class)) {
            sec.when(com.kaknnea.pos.util.SecurityUtil::currentUsername)
                    .thenReturn("dummyUser");
            when(userRepository.findByEmail("dummyUser"))
                    .thenReturn(Optional.of(CASHIER));

            // ensure logOperation doesn't NPE
            when(ticketOperationLogRepository.save(any()))
                    .thenAnswer(invocation -> {
                        com.kaknnea.pos.domain.TicketOperationLog log = invocation.getArgument(0);
                        log.setId(1L);
                        return log;
                    });
            resp = heldTicketService.upsert(req, null);
        }

        // Assert
        assertNotNull(resp);
        assertEquals("B2", resp.getTableName());
        verify(saleRepository, atLeastOnce()).save(any(Sale.class));
    }

    /**
     * Reproduces the reported bug: a ticket held/paid through the normal
     * POS product-grid "Hold" flow (this method, POST
     * /api/pos/open-tickets) never got Sale.exchangeRateKhr set at all —
     * SaleService#create/#createEstimate already froze it for their own
     * creation paths, but this one, used for the vast majority of real POS
     * sales, was missed. Its printed/previewed receipt then silently never
     * showed an exchange-rate line, however Settings was configured.
     */
    @Test
    void upsert_freezesTheCurrentKhrRate_onlyWhenCreatingABrandNewTicket() {
        HeldTicketDtos.UpsertRequest req = new HeldTicketDtos.UpsertRequest();
        req.setStatus("HOLD");
        req.setCashierId(99L);
        req.setShiftId(123L);
        req.setItems(List.of());
        when(shiftRepository.findById(123L)).thenReturn(Optional.of(openShift()));
        when(userRepository.findById(99L)).thenReturn(Optional.of(new com.kaknnea.pos.domain.User()));

        com.kaknnea.pos.domain.CurrencySetting khr = new com.kaknnea.pos.domain.CurrencySetting();
        khr.setCode("KHR");
        khr.setExchangeRate(new BigDecimal("4100"));
        when(currencySettingRepository.findByCode("KHR")).thenReturn(Optional.of(khr));

        when(saleRepository.save(any(Sale.class))).thenAnswer(invocation -> {
            Sale s = invocation.getArgument(0);
            s.setId(200L);
            return s;
        });

        try (var sec = org.mockito.Mockito.mockStatic(com.kaknnea.pos.util.SecurityUtil.class)) {
            sec.when(com.kaknnea.pos.util.SecurityUtil::currentUsername).thenReturn("dummyUser");
            when(userRepository.findByEmail("dummyUser"))
                    .thenReturn(Optional.of(CASHIER));
            when(ticketOperationLogRepository.save(any())).thenAnswer(invocation -> {
                com.kaknnea.pos.domain.TicketOperationLog log = invocation.getArgument(0);
                log.setId(1L);
                return log;
            });

            // First save (idOverride null, brand-new ticket) — must freeze the rate.
            heldTicketService.upsert(req, null);
            org.mockito.ArgumentCaptor<Sale> firstSave = org.mockito.ArgumentCaptor.forClass(Sale.class);
            verify(saleRepository, atLeastOnce()).save(firstSave.capture());
            assertEquals(new BigDecimal("4100"), firstSave.getValue().getExchangeRateKhr());

            // Second save of the SAME already-persisted ticket (idOverride set) —
            // must NOT re-freeze it even if Settings' rate has since changed.
            Sale existing = new Sale();
            existing.setId(200L);
            existing.setStatus("HOLD");
            existing.setExchangeRateKhr(new BigDecimal("4100"));
            when(saleRepository.findById(200L)).thenReturn(Optional.of(existing));
            khr.setExchangeRate(new BigDecimal("4200"));

            heldTicketService.upsert(req, 200L);
            assertEquals(new BigDecimal("4100"), existing.getExchangeRateKhr(),
                    "an update to an already-created ticket must never overwrite its frozen rate");
        }
    }

    @Test
    void upsert_acceptsLegacyCartPayload() {
        HeldTicketDtos.ProductPayload product = new HeldTicketDtos.ProductPayload();
        product.setId(5L);
        product.setPrice(BigDecimal.valueOf(2.25));

        HeldTicketDtos.LineRequest line = new HeldTicketDtos.LineRequest();
        line.setQty(BigDecimal.ONE);
        line.setProduct(product);

        HeldTicketDtos.UpsertRequest req = new HeldTicketDtos.UpsertRequest();
        req.setStatus("open");
        req.setCashierId(99L);
        req.setShiftId(123L);
        req.setCart(List.of(line));

        Product catalogProduct = new Product();
        catalogProduct.setPrice(BigDecimal.valueOf(2.25));
        when(shiftRepository.findById(123L)).thenReturn(Optional.of(openShift()));
        when(userRepository.findById(99L)).thenReturn(Optional.of(new com.kaknnea.pos.domain.User()));
        when(productRepository.findById(5L)).thenReturn(Optional.of(catalogProduct));
        when(saleRepository.save(any(Sale.class)))
                .thenAnswer(invocation -> {
                    Sale s = invocation.getArgument(0);
                    s.setId(77L);
                    return s;
                });

        try (var sec = org.mockito.Mockito.mockStatic(com.kaknnea.pos.util.SecurityUtil.class)) {
            sec.when(com.kaknnea.pos.util.SecurityUtil::currentUsername).thenReturn("dummyUser");
            when(userRepository.findByEmail("dummyUser"))
                    .thenReturn(Optional.of(CASHIER));
            when(ticketOperationLogRepository.save(any()))
                    .thenAnswer(invocation -> {
                        com.kaknnea.pos.domain.TicketOperationLog log = invocation.getArgument(0);
                        log.setId(1L);
                        return log;
                    });

            HeldTicketDtos.HeldTicketResponse resp = heldTicketService.upsert(req, null);

            assertNotNull(resp);
            assertEquals("HOLD", resp.getStatus());
            assertNotNull(resp.getCart());
            assertEquals(1, resp.getCart().size());
        }
    }

    /**
     * Reproduces the reported bug: applying a cart-level "10% off" discount
     * to a held ticket, then holding it (POST /api/pos/open-tickets), lost
     * the discount entirely — upsert() never read or persisted anything
     * about it, only per-line discounts survived. Verifies the resolved
     * discount amount round-trips through the response (so a re-fetch —
     * the actual Resume flow — can restore it into the cart) and is
     * correctly subtracted from the grand total, the same way
     * SaleService#create/update already do for a regular (non-held) sale.
     */
    @Test
    void upsert_persistsInvoiceDiscount_andFoldsItIntoGrandTotal() {
        HeldTicketDtos.ProductPayload product = new HeldTicketDtos.ProductPayload();
        product.setId(5L);
        product.setPrice(BigDecimal.valueOf(2.25));

        HeldTicketDtos.LineRequest line = new HeldTicketDtos.LineRequest();
        line.setQty(BigDecimal.ONE);
        line.setProduct(product);

        HeldTicketDtos.UpsertRequest req = new HeldTicketDtos.UpsertRequest();
        req.setStatus("open");
        req.setCashierId(99L);
        req.setShiftId(123L);
        req.setCart(List.of(line));
        req.setInvoiceDiscount(BigDecimal.valueOf(0.25));

        Product catalogProduct = new Product();
        catalogProduct.setPrice(BigDecimal.valueOf(2.25));
        when(shiftRepository.findById(123L)).thenReturn(Optional.of(openShift()));
        when(userRepository.findById(99L)).thenReturn(Optional.of(new com.kaknnea.pos.domain.User()));
        when(productRepository.findById(5L)).thenReturn(Optional.of(catalogProduct));
        when(saleRepository.save(any(Sale.class)))
                .thenAnswer(invocation -> {
                    Sale s = invocation.getArgument(0);
                    s.setId(78L);
                    return s;
                });

        try (var sec = org.mockito.Mockito.mockStatic(com.kaknnea.pos.util.SecurityUtil.class)) {
            sec.when(com.kaknnea.pos.util.SecurityUtil::currentUsername).thenReturn("dummyUser");
            when(userRepository.findByEmail("dummyUser"))
                    .thenReturn(Optional.of(CASHIER));
            when(ticketOperationLogRepository.save(any()))
                    .thenAnswer(invocation -> {
                        com.kaknnea.pos.domain.TicketOperationLog log = invocation.getArgument(0);
                        log.setId(1L);
                        return log;
                    });

            HeldTicketDtos.HeldTicketResponse resp = heldTicketService.upsert(req, null);

            assertNotNull(resp);
            assertEquals(0, BigDecimal.valueOf(0.25).compareTo(resp.getInvoiceDiscount()),
                    "the resolved discount amount must round-trip in the response");
            assertEquals(0, BigDecimal.valueOf(2.00).compareTo(resp.getTotal()),
                    "grand total must be subtotal (2.25) minus the invoice discount (0.25)");
        }
    }

    /**
     * Reproduces the reported bug: a table could order more of a tracked
     * product than was actually available, the kitchen would prepare and
     * serve it, and only then — at final payment/credit — would the
     * register discover the stock shortfall and refuse to let the bill be
     * closed at all. The fix moves the check to hold/edit time: upsert()
     * now asks SaleService whether the ticket's lines are actually coverable
     * (see SaleService#validateStockAvailableConsideringOpenOrders) and
     * must reject the whole request — nothing saved — the same way a
     * genuinely insufficient-stock walk-in sale already gets rejected.
     */
    @Test
    void upsert_rejectsTicket_whenStockCannotCoverIt() {
        HeldTicketDtos.ProductPayload product = new HeldTicketDtos.ProductPayload();
        product.setId(5L);
        product.setPrice(BigDecimal.valueOf(2.25));

        HeldTicketDtos.LineRequest line = new HeldTicketDtos.LineRequest();
        line.setQty(BigDecimal.valueOf(2));
        line.setProduct(product);

        HeldTicketDtos.UpsertRequest req = new HeldTicketDtos.UpsertRequest();
        req.setStatus("HOLD");
        req.setCashierId(99L);
        req.setShiftId(123L);
        req.setItems(List.of(line));

        Product catalogProduct = new Product();
        catalogProduct.setPrice(BigDecimal.valueOf(2.25));
        when(shiftRepository.findById(123L)).thenReturn(Optional.of(openShift()));
        when(userRepository.findById(99L)).thenReturn(Optional.of(new com.kaknnea.pos.domain.User()));
        when(productRepository.findById(5L)).thenReturn(Optional.of(catalogProduct));
        doThrow(new ApiException("Insufficient stock for Grilled Meat. Available: 1, requested: 2"))
                .when(saleService).validateStockAvailableConsideringOpenOrders(any(Sale.class));

        try (var sec = org.mockito.Mockito.mockStatic(com.kaknnea.pos.util.SecurityUtil.class)) {
            sec.when(com.kaknnea.pos.util.SecurityUtil::currentUsername).thenReturn("dummyUser");
            when(userRepository.findByEmail("dummyUser"))
                    .thenReturn(Optional.of(CASHIER));

            ApiException ex = assertThrows(ApiException.class, () -> heldTicketService.upsert(req, null));
            assertTrue(ex.getMessage().contains("Insufficient stock"));
        }
        verify(saleRepository, never()).save(any(Sale.class));
    }

    /** Happy-path counterpart to {@link #upsert_rejectsTicket_whenStockCannotCoverIt} — confirms the stock check actually runs (not just that a rejection propagates) and a coverable ticket still saves normally. */
    @Test
    void upsert_checksStockThenSaves_whenStockCoversIt() {
        HeldTicketDtos.ProductPayload product = new HeldTicketDtos.ProductPayload();
        product.setId(5L);
        product.setPrice(BigDecimal.valueOf(2.25));

        HeldTicketDtos.LineRequest line = new HeldTicketDtos.LineRequest();
        line.setQty(BigDecimal.ONE);
        line.setProduct(product);

        HeldTicketDtos.UpsertRequest req = new HeldTicketDtos.UpsertRequest();
        req.setStatus("HOLD");
        req.setCashierId(99L);
        req.setShiftId(123L);
        req.setItems(List.of(line));

        Product catalogProduct = new Product();
        catalogProduct.setPrice(BigDecimal.valueOf(2.25));
        when(shiftRepository.findById(123L)).thenReturn(Optional.of(openShift()));
        when(userRepository.findById(99L)).thenReturn(Optional.of(new com.kaknnea.pos.domain.User()));
        when(productRepository.findById(5L)).thenReturn(Optional.of(catalogProduct));
        when(saleRepository.save(any(Sale.class))).thenAnswer(invocation -> {
            Sale s = invocation.getArgument(0);
            s.setId(88L);
            return s;
        });

        try (var sec = org.mockito.Mockito.mockStatic(com.kaknnea.pos.util.SecurityUtil.class)) {
            sec.when(com.kaknnea.pos.util.SecurityUtil::currentUsername).thenReturn("dummyUser");
            when(userRepository.findByEmail("dummyUser"))
                    .thenReturn(Optional.of(CASHIER));
            when(ticketOperationLogRepository.save(any())).thenAnswer(invocation -> {
                com.kaknnea.pos.domain.TicketOperationLog log = invocation.getArgument(0);
                log.setId(1L);
                return log;
            });

            HeldTicketDtos.HeldTicketResponse resp = heldTicketService.upsert(req, null);
            assertNotNull(resp);
        }

        org.mockito.ArgumentCaptor<Sale> checked = org.mockito.ArgumentCaptor.forClass(Sale.class);
        verify(saleService).validateStockAvailableConsideringOpenOrders(checked.capture());
        assertEquals(1, checked.getValue().getLines().size(),
                "the check must run against the ticket's synced lines, not an empty/stale set");
        verify(saleRepository, atLeastOnce()).save(any(Sale.class));
    }

    /**
     * Reproduces the reported bug: the POS "+ New Order" session-card action
     * (see DiningSessionTicketCard on the Flutter side) attaches an
     * already-occupied table to the cart and lets the cashier Hold a
     * brand-new ticket for it — intentionally joining that table's existing
     * open dining session as another order, exactly like a second
     * waiter-submitted order would. Before the fix, this always failed with
     * 409 "Table is already in use by another open ticket" because
     * assertTableAvailable ran unconditionally whenever the table changed,
     * with no awareness that an open dining session makes a second ticket
     * expected rather than conflicting.
     */
    @Test
    void upsert_joinsExistingSessionInstead_whenTableAlreadyHasOneOpen() {
        HeldTicketDtos.UpsertRequest req = new HeldTicketDtos.UpsertRequest();
        req.setStatus("HOLD");
        req.setTableName("T3");
        req.setCashierId(99L);
        req.setShiftId(123L);
        req.setItems(List.of());

        RestaurantTable table = new RestaurantTable();
        table.setId(3L);
        table.setTableNumber("T3");
        when(tableRepository.findByTableNumber("T3")).thenReturn(Optional.of(table));
        when(shiftRepository.findById(123L)).thenReturn(Optional.of(openShift()));
        when(userRepository.findById(99L)).thenReturn(Optional.of(new com.kaknnea.pos.domain.User()));

        // The table already has an open dining session — countActiveByTableIdExcluding
        // is deliberately never stubbed here: the fix means it must never be
        // called at all in this case (verified below), so a stray call
        // would surface as an Answer-not-found Mockito failure instead of
        // silently returning 0.
        com.kaknnea.pos.domain.DiningSession existingSession =
                new com.kaknnea.pos.domain.DiningSession();
        existingSession.setId(500L);
        when(diningSessionService.findActiveSession(3L)).thenReturn(Optional.of(existingSession));
        when(diningSessionService.getOrOpenActiveSession(eq(table), any()))
                .thenReturn(existingSession);

        when(saleRepository.save(any(Sale.class))).thenAnswer(invocation -> {
            Sale s = invocation.getArgument(0);
            s.setId(56L);
            return s;
        });

        try (var sec = org.mockito.Mockito.mockStatic(com.kaknnea.pos.util.SecurityUtil.class)) {
            sec.when(com.kaknnea.pos.util.SecurityUtil::currentUsername).thenReturn("dummyUser");
            when(userRepository.findByEmail("dummyUser"))
                    .thenReturn(Optional.of(CASHIER));
            when(ticketOperationLogRepository.save(any())).thenAnswer(invocation -> {
                com.kaknnea.pos.domain.TicketOperationLog log = invocation.getArgument(0);
                log.setId(1L);
                return log;
            });

            HeldTicketDtos.HeldTicketResponse resp = heldTicketService.upsert(req, null);

            assertNotNull(resp);
            assertEquals("T3", resp.getTableName());
            verify(saleRepository, never()).countActiveByTableIdExcluding(any(), any());
        }
    }

    /** A table with no open dining session yet must still be protected — see the test above's doc comment for the contrast. */
    @Test
    void upsert_stillRejects_whenTableHasNoOpenSessionButIsOtherwiseOccupied() {
        HeldTicketDtos.UpsertRequest req = new HeldTicketDtos.UpsertRequest();
        req.setStatus("HOLD");
        req.setTableName("T4");
        req.setCashierId(99L);
        req.setShiftId(123L);
        req.setItems(List.of());

        RestaurantTable table = new RestaurantTable();
        table.setId(4L);
        table.setTableNumber("T4");
        when(tableRepository.findByTableNumber("T4")).thenReturn(Optional.of(table));
        when(shiftRepository.findById(123L)).thenReturn(Optional.of(openShift()));
        when(userRepository.findById(99L)).thenReturn(Optional.of(new com.kaknnea.pos.domain.User()));

        when(saleRepository.countActiveByTableIdExcluding(eq(4L), any())).thenReturn(1L);
        when(diningSessionService.findActiveSession(4L)).thenReturn(Optional.empty());

        try (var sec = org.mockito.Mockito.mockStatic(com.kaknnea.pos.util.SecurityUtil.class)) {
            sec.when(com.kaknnea.pos.util.SecurityUtil::currentUsername).thenReturn("dummyUser");
            when(userRepository.findByEmail("dummyUser"))
                    .thenReturn(Optional.of(CASHIER));

            var ex = assertThrows(
                    org.springframework.web.server.ResponseStatusException.class,
                    () -> heldTicketService.upsert(req, null));
            assertEquals(org.springframework.http.HttpStatus.CONFLICT, ex.getStatusCode());
        }
    }

    /**
     * Reproduces the reported bug: a ticket restored from VOID (see
     * SaleService#restore) always starts at zero lines — nothing adds
     * items back. The very first save after resuming it (the frontend's
     * "mark in_progress" call) sends that same empty snapshot before the
     * cashier has added anything, which used to hit the exact same
     * "every line was removed" branch below and immediately re-void the
     * ticket, before the cashier ever got a chance to put anything back on
     * it — their next Hold would then fail with "Only open tickets can be
     * updated". A ticket that already had zero lines when the save started
     * must stay open.
     */
    @Test
    void upsert_doesNotAutoVoid_aTicketThatAlreadyHadZeroLines() {
        Sale existing = new Sale();
        existing.setId(173L);
        existing.setStatus("HOLD");
        // Already empty — e.g. just restored from VOID, or freshly
        // resumed with nothing added back yet.
        assertTrue(existing.getLines().isEmpty());
        when(saleRepository.findById(173L)).thenReturn(Optional.of(existing));

        HeldTicketDtos.UpsertRequest req = new HeldTicketDtos.UpsertRequest();
        req.setStatus("in_progress");
        req.setItems(List.of());

        when(saleRepository.save(any(Sale.class))).thenAnswer(invocation -> invocation.getArgument(0));

        try (var sec = org.mockito.Mockito.mockStatic(com.kaknnea.pos.util.SecurityUtil.class)) {
            sec.when(com.kaknnea.pos.util.SecurityUtil::currentUsername).thenReturn("dummyUser");
            when(userRepository.findByEmail("dummyUser"))
                    .thenReturn(Optional.of(new com.kaknnea.pos.domain.User()));
            when(ticketOperationLogRepository.save(any())).thenAnswer(invocation -> {
                com.kaknnea.pos.domain.TicketOperationLog log = invocation.getArgument(0);
                log.setId(1L);
                return log;
            });

            HeldTicketDtos.HeldTicketResponse resp = heldTicketService.upsert(req, 173L);

            assertEquals("IN_PROGRESS", resp.getStatus());
        }
        verify(saleRepository, never()).save(argThat(s -> "VOID".equals(s.getStatus())));
    }

    /**
     * Regression guard for the original auto-void fix (commit
     * "fix(pos): auto-void a held ticket when its last line item is
     * deleted"): a ticket that DID have lines when the save started must
     * still auto-void when this save clears them all out — only the
     * already-empty case above is exempt.
     */
    @Test
    void upsert_stillAutoVoids_whenAnExistingTicketsLastLineIsRemoved() {
        Sale existing = new Sale();
        existing.setId(174L);
        existing.setStatus("HOLD");
        SaleLine line = new SaleLine();
        line.setLineTotal(BigDecimal.TEN);
        existing.getLines().add(line);
        when(saleRepository.findById(174L)).thenReturn(Optional.of(existing));

        HeldTicketDtos.UpsertRequest req = new HeldTicketDtos.UpsertRequest();
        req.setStatus("HOLD");
        req.setItems(List.of());

        when(saleRepository.save(any(Sale.class))).thenAnswer(invocation -> invocation.getArgument(0));

        try (var sec = org.mockito.Mockito.mockStatic(com.kaknnea.pos.util.SecurityUtil.class)) {
            sec.when(com.kaknnea.pos.util.SecurityUtil::currentUsername).thenReturn("dummyUser");
            when(userRepository.findByEmail("dummyUser"))
                    .thenReturn(Optional.of(new com.kaknnea.pos.domain.User()));
            when(ticketOperationLogRepository.save(any())).thenAnswer(invocation -> {
                com.kaknnea.pos.domain.TicketOperationLog log = invocation.getArgument(0);
                log.setId(1L);
                return log;
            });

            HeldTicketDtos.HeldTicketResponse resp = heldTicketService.upsert(req, 174L);

            assertEquals("VOID", resp.getStatus());
        }
    }

    /**
     * End-to-end regression for the restored-empty-ticket fix: a ticket
     * restored from VOID and resumed (see
     * upsert_doesNotAutoVoid_aTicketThatAlreadyHadZeroLines above) still has
     * zero lines until the cashier adds something back. Holding it once an
     * item has been added must succeed normally — before the fix, the
     * ticket would already have been auto-voided during resume, and this
     * Hold would instead fail with "Only open tickets can be updated".
     */
    @Test
    void upsert_holdSucceeds_afterAddingAnItemToARestoredEmptyTicket() {
        Sale existing = new Sale();
        existing.setId(176L);
        existing.setStatus("IN_PROGRESS");
        assertTrue(existing.getLines().isEmpty());
        when(saleRepository.findById(176L)).thenReturn(Optional.of(existing));

        HeldTicketDtos.ProductPayload product = new HeldTicketDtos.ProductPayload();
        product.setId(5L);
        product.setPrice(BigDecimal.valueOf(2.25));

        HeldTicketDtos.LineRequest line = new HeldTicketDtos.LineRequest();
        line.setQty(BigDecimal.ONE);
        line.setProduct(product);

        HeldTicketDtos.UpsertRequest req = new HeldTicketDtos.UpsertRequest();
        req.setStatus("HOLD");
        req.setItems(List.of(line));

        when(productRepository.findById(5L)).thenReturn(Optional.of(new Product()));
        when(saleRepository.save(any(Sale.class))).thenAnswer(invocation -> invocation.getArgument(0));

        try (var sec = org.mockito.Mockito.mockStatic(com.kaknnea.pos.util.SecurityUtil.class)) {
            sec.when(com.kaknnea.pos.util.SecurityUtil::currentUsername).thenReturn("dummyUser");
            when(userRepository.findByEmail("dummyUser"))
                    .thenReturn(Optional.of(new com.kaknnea.pos.domain.User()));
            when(ticketOperationLogRepository.save(any())).thenAnswer(invocation -> {
                com.kaknnea.pos.domain.TicketOperationLog log = invocation.getArgument(0);
                log.setId(1L);
                return log;
            });

            HeldTicketDtos.HeldTicketResponse resp = heldTicketService.upsert(req, 176L);

            assertEquals("HOLD", resp.getStatus());
            assertEquals(1, resp.getCart().size());
        }
        verify(saleRepository, never()).save(argThat(s -> "VOID".equals(s.getStatus())));
    }

    /**
     * Manager/admin recovery for a ticket stuck IN_PROGRESS (see
     * HeldTicketService#release's doc comment): the ticket goes back to
     * HOLD with its lines and grand total exactly as they were — this is
     * not a re-hold, so nothing gets recalculated or re-synced.
     */
    @Test
    void release_movesInProgressTicketBackToHold_preservingLinesAndTotal() {
        Sale existing = new Sale();
        existing.setId(300L);
        existing.setStatus("IN_PROGRESS");
        Product product = new Product();
        product.setId(5L);
        SaleLine line = new SaleLine();
        line.setProduct(product);
        line.setQuantity(BigDecimal.ONE);
        line.setUnitPrice(BigDecimal.TEN);
        line.setLineTotal(BigDecimal.TEN);
        existing.getLines().add(line);
        existing.setGrandTotal(BigDecimal.TEN);
        when(saleRepository.findByIdForUpdate(300L)).thenReturn(Optional.of(existing));
        when(saleRepository.save(any(Sale.class))).thenAnswer(invocation -> invocation.getArgument(0));

        HeldTicketDtos.ReleaseRequest req = new HeldTicketDtos.ReleaseRequest();
        req.setReason("Staff device disconnected");

        try (var sec = org.mockito.Mockito.mockStatic(com.kaknnea.pos.util.SecurityUtil.class)) {
            sec.when(com.kaknnea.pos.util.SecurityUtil::currentUsername).thenReturn("managerUser");
            when(userRepository.findByEmail("managerUser"))
                    .thenReturn(Optional.of(new com.kaknnea.pos.domain.User()));
            when(ticketOperationLogRepository.save(any())).thenAnswer(invocation -> {
                com.kaknnea.pos.domain.TicketOperationLog log = invocation.getArgument(0);
                log.setId(1L);
                return log;
            });

            HeldTicketDtos.HeldTicketResponse resp = heldTicketService.release(300L, req);

            assertEquals("HOLD", resp.getStatus());
            assertEquals(1, resp.getCart().size(), "the ticket's lines must survive the release untouched");
            assertEquals(0, BigDecimal.TEN.compareTo(resp.getTotal()), "release must not recalculate totals");
        }

        verify(auditService).log(any(), eq("RELEASE_IN_PROGRESS_TICKET"), eq("Sale"), eq("300"), any(), any());
    }

    /** Records who released the ticket, its previous/new status, and the optional reason — see AuditService#log. */
    @Test
    void release_writesAnAuditEntryWithPreviousAndNewStatusAndReason() {
        Sale existing = new Sale();
        existing.setId(305L);
        existing.setStatus("IN_PROGRESS");
        when(saleRepository.findByIdForUpdate(305L)).thenReturn(Optional.of(existing));
        when(saleRepository.save(any(Sale.class))).thenAnswer(invocation -> invocation.getArgument(0));

        HeldTicketDtos.ReleaseRequest req = new HeldTicketDtos.ReleaseRequest();
        req.setReason("Staff device disconnected");

        try (var sec = org.mockito.Mockito.mockStatic(com.kaknnea.pos.util.SecurityUtil.class)) {
            sec.when(com.kaknnea.pos.util.SecurityUtil::currentUsername).thenReturn("managerUser");
            when(userRepository.findByEmail("managerUser"))
                    .thenReturn(Optional.of(new com.kaknnea.pos.domain.User()));
            when(ticketOperationLogRepository.save(any())).thenAnswer(invocation -> {
                com.kaknnea.pos.domain.TicketOperationLog log = invocation.getArgument(0);
                log.setId(1L);
                return log;
            });

            heldTicketService.release(305L, req);
        }

        org.mockito.ArgumentCaptor<Object> before = org.mockito.ArgumentCaptor.forClass(Object.class);
        org.mockito.ArgumentCaptor<Object> after = org.mockito.ArgumentCaptor.forClass(Object.class);
        verify(auditService).log(any(), eq("RELEASE_IN_PROGRESS_TICKET"), eq("Sale"), eq("305"),
                before.capture(), after.capture());

        assertEquals("IN_PROGRESS", ((java.util.Map<?, ?>) before.getValue()).get("status"));
        assertEquals("HOLD", ((java.util.Map<?, ?>) after.getValue()).get("status"));
        assertEquals("Staff device disconnected", ((java.util.Map<?, ?>) after.getValue()).get("reason"));
    }

    @Test
    void release_rejectsATicketThatIsAlreadyHold() {
        Sale existing = new Sale();
        existing.setId(301L);
        existing.setStatus("HOLD");
        when(saleRepository.findByIdForUpdate(301L)).thenReturn(Optional.of(existing));

        ApiException ex = assertThrows(ApiException.class, () -> heldTicketService.release(301L, null));
        assertTrue(ex.getMessage().contains("HOLD"));
        verify(saleRepository, never()).save(any());
        verifyNoInteractions(auditService);
    }

    @Test
    void release_rejectsAVoidedTicket() {
        Sale existing = new Sale();
        existing.setId(302L);
        existing.setStatus("VOID");
        when(saleRepository.findByIdForUpdate(302L)).thenReturn(Optional.of(existing));

        assertThrows(ApiException.class, () -> heldTicketService.release(302L, null));
        verify(saleRepository, never()).save(any());
        verifyNoInteractions(auditService);
    }

    @Test
    void release_rejectsAPaidTicket() {
        Sale existing = new Sale();
        existing.setId(303L);
        existing.setStatus("PAID");
        when(saleRepository.findByIdForUpdate(303L)).thenReturn(Optional.of(existing));

        assertThrows(ApiException.class, () -> heldTicketService.release(303L, null));
        verify(saleRepository, never()).save(any());
        verifyNoInteractions(auditService);
    }

    /**
     * A retried/duplicate release call (e.g. a manager double-tapping
     * "Release", or a client retry after a dropped response) must not
     * silently re-apply or double-audit — the ticket is already HOLD after
     * the first call succeeds, so the second call hits the same status
     * guard as releasing any other non-IN_PROGRESS ticket.
     */
    @Test
    void release_isSafeToRetry_secondCallOnAnAlreadyReleasedTicketIsRejected() {
        Sale existing = new Sale();
        existing.setId(304L);
        existing.setStatus("IN_PROGRESS");
        when(saleRepository.findByIdForUpdate(304L)).thenReturn(Optional.of(existing));
        when(saleRepository.save(any(Sale.class))).thenAnswer(invocation -> invocation.getArgument(0));

        try (var sec = org.mockito.Mockito.mockStatic(com.kaknnea.pos.util.SecurityUtil.class)) {
            sec.when(com.kaknnea.pos.util.SecurityUtil::currentUsername).thenReturn("managerUser");
            when(userRepository.findByEmail("managerUser"))
                    .thenReturn(Optional.of(new com.kaknnea.pos.domain.User()));
            when(ticketOperationLogRepository.save(any())).thenAnswer(invocation -> {
                com.kaknnea.pos.domain.TicketOperationLog log = invocation.getArgument(0);
                log.setId(1L);
                return log;
            });

            HeldTicketDtos.HeldTicketResponse first = heldTicketService.release(304L, null);
            assertEquals("HOLD", first.getStatus());

            assertThrows(ApiException.class, () -> heldTicketService.release(304L, null));
        }

        verify(auditService, times(1))
                .log(any(), eq("RELEASE_IN_PROGRESS_TICKET"), any(), any(), any(), any());
    }

    // ── Automatic stale-IN_PROGRESS-ticket recovery ─────────────────────────

    @Test
    void staleTimeoutMinutes_usesBusinessSettingsValue_whenRowExists() {
        com.kaknnea.pos.domain.BusinessSettings settings = new com.kaknnea.pos.domain.BusinessSettings();
        settings.setHeldTicketStaleTimeoutMinutes(45);
        when(businessSettingsRepository.findFirstByOrderByIdAsc()).thenReturn(Optional.of(settings));

        assertEquals(45, heldTicketService.staleTimeoutMinutes());
    }

    /** A fresh install with no BusinessSettings row yet must still get a safe number — see LoyaltyService#earnRate's identical fallback. */
    @Test
    void staleTimeoutMinutes_fallsBackToConfiguredDefault_whenNoBusinessSettingsRowExists() {
        when(businessSettingsRepository.findFirstByOrderByIdAsc()).thenReturn(Optional.empty());

        assertEquals(30, heldTicketService.staleTimeoutMinutes());
    }

    @Test
    void findStaleInProgressTicketIds_delegatesToTheRepositoryQuery() {
        Instant cutoff = Instant.now();
        when(saleRepository.findStaleInProgressTicketIds(cutoff)).thenReturn(List.of(1L, 2L));

        assertEquals(List.of(1L, 2L), heldTicketService.findStaleInProgressTicketIds(cutoff));
    }

    @Test
    void autoReleaseIfStillStale_doesNothing_whenLastActivityIsRecent() {
        Sale existing = new Sale();
        existing.setId(400L);
        existing.setStatus("IN_PROGRESS");
        existing.setLastActivityAt(Instant.now().minus(java.time.Duration.ofMinutes(1)));
        when(saleRepository.findByIdForUpdate(400L)).thenReturn(Optional.of(existing));

        boolean released = heldTicketService.autoReleaseIfStillStale(
                400L, Instant.now().minus(java.time.Duration.ofMinutes(30)));

        assertFalse(released);
        assertEquals("IN_PROGRESS", existing.getStatus());
        verify(saleRepository, never()).save(any());
        verifyNoInteractions(auditService);
    }

    /**
     * Regression test for a real bug this exact scenario caught end-to-end
     * (HeldTicketLifecycleRegressionTest) that this Mockito-only test could
     * not: {@code audit_logs.actor_id} is NOT NULL in the schema, so the
     * original {@code auditService.log(null, ...)} call threw a real
     * DataIntegrityViolationException against MySQL and rolled back the
     * whole release — silently, since the scheduler catches and just logs
     * per-ticket failures. Fixed by resolving the seeded SYSTEM_ADMIN
     * account as the actor instead; this test stubs that lookup and
     * asserts the resolved user is what actually gets passed, not just
     * that *some* actor argument was supplied.
     */
    @Test
    void autoReleaseIfStillStale_releasesToHold_whenLastActivityIsOlderThanCutoff() {
        Sale existing = new Sale();
        existing.setId(401L);
        existing.setStatus("IN_PROGRESS");
        existing.setLastActivityAt(Instant.now().minus(java.time.Duration.ofHours(1)));
        when(saleRepository.findByIdForUpdate(401L)).thenReturn(Optional.of(existing));
        when(saleRepository.save(any(Sale.class))).thenAnswer(invocation -> invocation.getArgument(0));
        when(ticketOperationLogRepository.save(any())).thenAnswer(invocation -> {
            com.kaknnea.pos.domain.TicketOperationLog log = invocation.getArgument(0);
            log.setId(1L);
            return log;
        });
        com.kaknnea.pos.domain.User systemAdmin = new com.kaknnea.pos.domain.User();
        systemAdmin.setId(999L);
        when(userRepository.findByEmail("system.admin@kaknnea.local")).thenReturn(Optional.of(systemAdmin));

        boolean released = heldTicketService.autoReleaseIfStillStale(
                401L, Instant.now().minus(java.time.Duration.ofMinutes(30)));

        assertTrue(released);
        assertEquals("HOLD", existing.getStatus());
        assertNull(existing.getLastActivityAt(), "resume metadata must be cleared on auto-release, same as manual release");
        verify(auditService).log(eq(systemAdmin), eq("AUTO_RELEASE_STALE_TICKET"), eq("Sale"), eq("401"), any(), any());
    }

    /** The NOT NULL constraint means a missing seed account must not silently corrupt data — it should fail loudly (and get retried on the next sweep tick), never write a broken row. */
    @Test
    void autoReleaseIfStillStale_propagates_whenSystemActorAccountIsMissing() {
        Sale existing = new Sale();
        existing.setId(406L);
        existing.setStatus("IN_PROGRESS");
        existing.setLastActivityAt(Instant.now().minus(java.time.Duration.ofHours(1)));
        when(saleRepository.findByIdForUpdate(406L)).thenReturn(Optional.of(existing));
        when(saleRepository.save(any(Sale.class))).thenAnswer(invocation -> invocation.getArgument(0));
        when(userRepository.findByEmail("system.admin@kaknnea.local")).thenReturn(Optional.empty());
        doThrow(new org.springframework.dao.DataIntegrityViolationException("actor_id cannot be null"))
                .when(auditService).log(isNull(), eq("AUTO_RELEASE_STALE_TICKET"), any(), any(), any(), any());

        assertThrows(org.springframework.dao.DataIntegrityViolationException.class,
                () -> heldTicketService.autoReleaseIfStillStale(
                        406L, Instant.now().minus(java.time.Duration.ofMinutes(30))));
    }

    @Test
    void autoReleaseIfStillStale_preservesLineItems() {
        Sale existing = new Sale();
        existing.setId(402L);
        existing.setStatus("IN_PROGRESS");
        existing.setLastActivityAt(Instant.now().minus(java.time.Duration.ofHours(1)));
        SaleLine coffee = new SaleLine();
        coffee.setLineTotal(BigDecimal.valueOf(2.5));
        SaleLine cake = new SaleLine();
        cake.setLineTotal(BigDecimal.valueOf(4));
        existing.getLines().add(coffee);
        existing.getLines().add(cake);
        when(saleRepository.findByIdForUpdate(402L)).thenReturn(Optional.of(existing));
        when(saleRepository.save(any(Sale.class))).thenAnswer(invocation -> invocation.getArgument(0));
        when(ticketOperationLogRepository.save(any())).thenAnswer(invocation -> {
            com.kaknnea.pos.domain.TicketOperationLog log = invocation.getArgument(0);
            log.setId(1L);
            return log;
        });

        boolean released = heldTicketService.autoReleaseIfStillStale(
                402L, Instant.now().minus(java.time.Duration.ofMinutes(30)));

        assertTrue(released);
        assertEquals("HOLD", existing.getStatus());
        assertEquals(2, existing.getLines().size(), "auto-release must never touch the ticket's line items");
    }

    /**
     * Reproduces exactly the race the audit flagged: a stale-looking ticket
     * (last touched an hour ago) gets genuinely edited again — upsert()
     * must refresh lastActivityAt so a stale check against that same old
     * cutoff no longer releases it.
     */
    @Test
    void upsert_refreshesLastActivityAt_soASubsequentStaleCheckNoLongerReleasesIt() {
        Sale existing = new Sale();
        existing.setId(403L);
        existing.setStatus("IN_PROGRESS");
        existing.setLastActivityAt(Instant.now().minus(java.time.Duration.ofHours(2)));
        when(saleRepository.findById(403L)).thenReturn(Optional.of(existing));

        HeldTicketDtos.UpsertRequest req = new HeldTicketDtos.UpsertRequest();
        req.setStatus("in_progress");
        req.setItems(List.of());
        when(saleRepository.save(any(Sale.class))).thenAnswer(invocation -> invocation.getArgument(0));

        try (var sec = org.mockito.Mockito.mockStatic(com.kaknnea.pos.util.SecurityUtil.class)) {
            sec.when(com.kaknnea.pos.util.SecurityUtil::currentUsername).thenReturn("dummyUser");
            when(userRepository.findByEmail("dummyUser"))
                    .thenReturn(Optional.of(new com.kaknnea.pos.domain.User()));
            when(ticketOperationLogRepository.save(any())).thenAnswer(invocation -> {
                com.kaknnea.pos.domain.TicketOperationLog log = invocation.getArgument(0);
                log.setId(1L);
                return log;
            });

            heldTicketService.upsert(req, 403L);
        }

        assertNotNull(existing.getLastActivityAt());
        assertTrue(existing.getLastActivityAt().isAfter(Instant.now().minus(java.time.Duration.ofMinutes(1))),
                "upsert (resume/hold/edit) must stamp a fresh lastActivityAt");

        // The sweep now runs with a cutoff that WOULD have caught this
        // ticket under its old (2-hours-ago) timestamp — the fresh re-check
        // inside autoReleaseIfStillStale must see the just-refreshed
        // timestamp instead and decline to release it.
        boolean released = heldTicketService.autoReleaseIfStillStale(
                403L, Instant.now().minus(java.time.Duration.ofMinutes(30)));

        assertFalse(released, "a ticket touched again after the sweep's candidate query must not be released");
        assertEquals("IN_PROGRESS", existing.getStatus());
    }

    /**
     * The exact scenario the task calls out: a manager's manual release and
     * the scheduler's sweep reach the same ticket at nearly the same time.
     * Whichever gets the row lock first wins; the other must see the
     * already-changed status and silently no-op — never a duplicate
     * transition or a thrown error from the scheduler side.
     */
    @Test
    void managerRelease_thenSchedulerSweep_doesNotDoubleRelease() {
        Sale existing = new Sale();
        existing.setId(404L);
        existing.setStatus("IN_PROGRESS");
        existing.setLastActivityAt(Instant.now().minus(java.time.Duration.ofHours(1)));
        when(saleRepository.findByIdForUpdate(404L)).thenReturn(Optional.of(existing));
        when(saleRepository.save(any(Sale.class))).thenAnswer(invocation -> invocation.getArgument(0));

        try (var sec = org.mockito.Mockito.mockStatic(com.kaknnea.pos.util.SecurityUtil.class)) {
            sec.when(com.kaknnea.pos.util.SecurityUtil::currentUsername).thenReturn("managerUser");
            when(userRepository.findByEmail("managerUser"))
                    .thenReturn(Optional.of(new com.kaknnea.pos.domain.User()));
            when(ticketOperationLogRepository.save(any())).thenAnswer(invocation -> {
                com.kaknnea.pos.domain.TicketOperationLog log = invocation.getArgument(0);
                log.setId(1L);
                return log;
            });

            // Manager wins the race for the row lock first.
            HeldTicketDtos.HeldTicketResponse managerResult = heldTicketService.release(404L, null);
            assertEquals("HOLD", managerResult.getStatus());

            // Scheduler's candidate query had already captured this ticket
            // as IN_PROGRESS+stale before the manager's release landed.
            boolean autoReleased = heldTicketService.autoReleaseIfStillStale(
                    404L, Instant.now().minus(java.time.Duration.ofMinutes(30)));
            assertFalse(autoReleased, "the scheduler must not act on a ticket a manager already released");
        }

        verify(auditService, times(1)).log(any(), eq("RELEASE_IN_PROGRESS_TICKET"), any(), any(), any(), any());
        verify(auditService, never()).log(any(), eq("AUTO_RELEASE_STALE_TICKET"), any(), any(), any(), any());
    }

    @Test
    void autoReleaseIfStillStale_neverTouchesHoldVoidOrPaidTickets() {
        long[] ids = {410L, 411L, 412L};
        String[] statuses = {"HOLD", "VOID", "PAID"};
        for (int i = 0; i < ids.length; i++) {
            Sale existing = new Sale();
            existing.setId(ids[i]);
            existing.setStatus(statuses[i]);
            existing.setLastActivityAt(Instant.now().minus(java.time.Duration.ofHours(1)));
            when(saleRepository.findByIdForUpdate(ids[i])).thenReturn(Optional.of(existing));

            boolean released = heldTicketService.autoReleaseIfStillStale(
                    ids[i], Instant.now().minus(java.time.Duration.ofMinutes(30)));

            assertFalse(released, statuses[i] + " ticket must never be touched by the sweep");
            assertEquals(statuses[i], existing.getStatus());
        }
        verify(saleRepository, never()).save(any());
        verifyNoInteractions(auditService);
    }

    // ── explicit shiftId (P2) ───────────────────────────────────────────

    /** An open ticket 173 on {@code ticketShift}, upserted by "dummyUser" ({@code actor}) naming {@code requested}. */
    private HeldTicketDtos.HeldTicketResponse upsertNamingShift(com.kaknnea.pos.domain.Shift ticketShift,
            com.kaknnea.pos.domain.Shift requested, com.kaknnea.pos.domain.User actor, String role) {
        Sale existing = new Sale();
        existing.setId(173L);
        existing.setStatus("HOLD");
        existing.setShift(ticketShift);
        when(saleRepository.findById(173L)).thenReturn(Optional.of(existing));
        when(shiftRepository.findById(requested.getId())).thenReturn(Optional.of(requested));

        HeldTicketDtos.UpsertRequest req = new HeldTicketDtos.UpsertRequest();
        req.setStatus("HOLD");
        req.setShiftId(requested.getId());
        req.setItems(List.of());

        var context = org.springframework.security.core.context.SecurityContextHolder.createEmptyContext();
        if (role != null) {
            context.setAuthentication(new org.springframework.security.authentication.TestingAuthenticationToken(
                    "dummyUser", "n/a", role));
        }
        org.springframework.security.core.context.SecurityContextHolder.setContext(context);
        try (var sec = org.mockito.Mockito.mockStatic(com.kaknnea.pos.util.SecurityUtil.class)) {
            sec.when(com.kaknnea.pos.util.SecurityUtil::currentUsername).thenReturn("dummyUser");
            when(userRepository.findByEmail("dummyUser")).thenReturn(Optional.of(actor));
            lenient().when(saleRepository.save(any(Sale.class))).thenAnswer(invocation -> invocation.getArgument(0));
            lenient().when(ticketOperationLogRepository.save(any())).thenAnswer(invocation -> {
                com.kaknnea.pos.domain.TicketOperationLog log = invocation.getArgument(0);
                log.setId(1L);
                return log;
            });
            return heldTicketService.upsert(req, 173L);
        } finally {
            org.springframework.security.core.context.SecurityContextHolder.clearContext();
        }
    }

    @Test
    void upsert_withShiftId_acceptsTheOpenersOwnOpenShift() {
        var resp = upsertNamingShift(null, shift(123L, "OPEN", CASHIER, store(1L)), CASHIER, null);

        assertEquals(123L, resp.getShiftId());
    }

    @Test
    void upsert_withShiftId_acceptsAnotherCashiersOpenShift_forAManager_inTheSameStore() {
        var ticketShift = shift(120L, "OPEN", cashier(8L), store(1L));
        var requested = shift(123L, "OPEN", cashier(8L), store(1L));

        var resp = upsertNamingShift(ticketShift, requested, CASHIER, "PERM_SHIFTS_CURRENT_FORCE_CLOSE");

        assertEquals(123L, resp.getShiftId());
    }

    @Test
    void upsert_withShiftId_rejectsAnotherCashiersShift_forANonManager() {
        var requested = shift(123L, "OPEN", cashier(8L), store(1L));

        ApiException e = assertThrows(ApiException.class,
                () -> upsertNamingShift(null, requested, CASHIER, "ROLE_CASHIER"));

        assertTrue(e.getMessage().contains("belongs to another cashier"), e.getMessage());
        verify(saleRepository, never()).save(any(Sale.class));
    }

    @Test
    void upsert_withShiftId_rejectsAClosedShift_evenForTheOpener() {
        ApiException e = assertThrows(ApiException.class,
                () -> upsertNamingShift(null, shift(123L, "CLOSED", CASHIER, store(1L)), CASHIER, null));

        assertTrue(e.getMessage().contains("is not open"), e.getMessage());
        verify(saleRepository, never()).save(any(Sale.class));
    }

    @Test
    void upsert_withShiftId_rejectsAPendingApprovalShift_evenForAManager() {
        ApiException e = assertThrows(ApiException.class,
                () -> upsertNamingShift(null, shift(123L, "PENDING_APPROVAL", cashier(8L), store(1L)), CASHIER,
                        "PERM_SHIFTS_CURRENT_FORCE_CLOSE"));

        assertTrue(e.getMessage().contains("is not open"), e.getMessage());
        verify(saleRepository, never()).save(any(Sale.class));
    }

    @Test
    void upsert_withShiftId_rejectsAShiftOfADifferentStoreThanTheTicketsShift_evenForAManager() {
        var ticketShift = shift(120L, "OPEN", CASHIER, store(1L));
        var requested = shift(123L, "OPEN", CASHIER, store(2L));

        ApiException e = assertThrows(ApiException.class,
                () -> upsertNamingShift(ticketShift, requested, CASHIER, "PERM_SHIFTS_CURRENT_FORCE_CLOSE"));

        assertTrue(e.getMessage().contains("different store"), e.getMessage());
        verify(saleRepository, never()).save(any(Sale.class));
    }

    @Test
    void upsert_withShiftId_comparesTheTicketsLegacyShiftThroughItsRegisterStore() {
        var register = new com.kaknnea.pos.domain.Register();
        register.setStore(store(1L));
        var ticketShift = shift(120L, "OPEN", CASHIER, null); // legacy: no store of its own
        ticketShift.setRegister(register);
        var requested = shift(123L, "OPEN", CASHIER, store(2L));

        assertThrows(ApiException.class, () -> upsertNamingShift(ticketShift, requested, CASHIER, null));
    }

    @Test
    void upsert_withoutShiftId_keepsTheTicketsShift_andNeverLooksOneUp() {
        Sale existing = new Sale();
        existing.setId(173L);
        existing.setStatus("HOLD");
        var ticketShift = shift(120L, "OPEN", CASHIER, store(1L));
        existing.setShift(ticketShift);
        when(saleRepository.findById(173L)).thenReturn(Optional.of(existing));
        HeldTicketDtos.UpsertRequest req = new HeldTicketDtos.UpsertRequest();
        req.setStatus("HOLD");
        req.setItems(List.of());
        when(saleRepository.save(any(Sale.class))).thenAnswer(invocation -> invocation.getArgument(0));

        try (var sec = org.mockito.Mockito.mockStatic(com.kaknnea.pos.util.SecurityUtil.class)) {
            sec.when(com.kaknnea.pos.util.SecurityUtil::currentUsername).thenReturn("dummyUser");
            when(userRepository.findByEmail("dummyUser")).thenReturn(Optional.of(CASHIER));
            when(ticketOperationLogRepository.save(any())).thenAnswer(invocation -> {
                com.kaknnea.pos.domain.TicketOperationLog log = invocation.getArgument(0);
                log.setId(1L);
                return log;
            });

            var resp = heldTicketService.upsert(req, 173L);

            assertEquals(120L, resp.getShiftId());
        }
        verify(shiftRepository, never()).findById(any());
    }
}
