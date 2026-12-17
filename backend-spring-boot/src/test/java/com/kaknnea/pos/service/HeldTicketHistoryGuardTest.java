package com.kaknnea.pos.service;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertSame;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.doThrow;
import static org.mockito.Mockito.lenient;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.mockStatic;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.times;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;

import ch.qos.logback.classic.Level;
import ch.qos.logback.classic.spi.ILoggingEvent;
import ch.qos.logback.core.read.ListAppender;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.Sale;
import com.kaknnea.pos.domain.SaleLine;
import com.kaknnea.pos.domain.TicketOperationLog;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.dto.HeldTicketDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.BusinessSettingsRepository;
import com.kaknnea.pos.repository.CurrencySettingRepository;
import com.kaknnea.pos.repository.CustomerRepository;
import com.kaknnea.pos.repository.PredefinedTicketRepository;
import com.kaknnea.pos.repository.ProductRepository;
import com.kaknnea.pos.repository.SaleRepository;
import com.kaknnea.pos.repository.ShiftRepository;
import com.kaknnea.pos.repository.TableRepository;
import com.kaknnea.pos.repository.TicketOperationLogRepository;
import com.kaknnea.pos.repository.UserRepository;
import com.kaknnea.pos.util.SecurityUtil;
import java.math.BigDecimal;
import java.time.Instant;
import java.util.ArrayList;
import java.util.List;
import java.util.Optional;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.ArgumentCaptor;
import org.mockito.InjectMocks;
import org.mockito.Mock;
import org.mockito.MockedStatic;
import org.mockito.junit.jupiter.MockitoExtension;
import org.mockito.junit.jupiter.MockitoSettings;
import org.mockito.quality.Strictness;
import org.slf4j.LoggerFactory;
import org.springframework.test.util.ReflectionTestUtils;

/**
 * Database-free: held-ticket mutations that would remove, replace or detach sale lines refuse a ticket whose lines have
 * stock or delivery history (Phase 2B-3b.64B), and the abandoned-draft sweep skips such a draft instead of voiding it.
 *
 * <p>{@link SaleService} is a mock here, so these tests prove WHEN {@code HeldTicketService} asks the guard, WHICH lines
 * it passes, and that a refusal happens before anything is changed. The guard's own decision (counters, delivery-note
 * references) is proven in {@code SaleServiceGuardTest}. Nothing here proves a database rollback.
 */
@ExtendWith(MockitoExtension.class)
@MockitoSettings(strictness = Strictness.LENIENT)
class HeldTicketHistoryGuardTest {

    @Mock private SaleRepository saleRepository;
    @Mock private ProductRepository productRepository;
    @Mock private CustomerRepository customerRepository;
    @Mock private ShiftRepository shiftRepository;
    @Mock private TableRepository tableRepository;
    @Mock private UserRepository userRepository;
    @Mock private PredefinedTicketRepository predefinedTicketRepository;
    @Mock private TicketOperationLogRepository ticketOperationLogRepository;
    @Mock private DiningSessionService diningSessionService;
    @Mock private CurrencySettingRepository currencySettingRepository;
    @Mock private SaleService saleService;
    @Mock private AuditService auditService;
    @Mock private BusinessSettingsRepository businessSettingsRepository;

    @InjectMocks private HeldTicketService heldTicketService;

    private ListAppender<ILoggingEvent> logs;
    private ch.qos.logback.classic.Logger serviceLogger;

    @BeforeEach
    void setUp() {
        heldTicketService.setObjectMapper(new ObjectMapper());
        heldTicketService.setDefaultStaleTimeoutMinutes(30);
        serviceLogger = (ch.qos.logback.classic.Logger) LoggerFactory.getLogger(HeldTicketService.class);
        logs = new ListAppender<>();
        logs.start();
        serviceLogger.addAppender(logs);
    }

    @AfterEach
    void detachAppender() {
        serviceLogger.detachAppender(logs);
    }

    // ── fixtures ────────────────────────────────────────────────────────

    private static SaleLine line(long id, String quantity) {
        Product product = new Product();
        product.setId(5L);
        product.setNameEn("Flour");
        SaleLine l = new SaleLine();
        l.setId(id);
        l.setProduct(product);
        l.setQuantity(new BigDecimal(quantity));
        l.setUnitPrice(new BigDecimal("2.00"));
        l.setLineDiscount(BigDecimal.ZERO);
        l.setLineTotal(new BigDecimal(quantity).multiply(new BigDecimal("2.00")));
        l.setStockDeductedQuantity(BigDecimal.ZERO);
        return l;
    }

    private static Sale ticket(long id, String status, SaleLine... lines) {
        Sale s = new Sale();
        s.setId(id);
        s.setStatus(status);
        for (SaleLine l : lines) {
            l.setSale(s);
            s.getLines().add(l);
        }
        return s;
    }

    private static final ApiException BLOCKED = new ApiException("blocked: stock or delivery history");

    private MockedStatic<SecurityUtil> actor() {
        MockedStatic<SecurityUtil> sec = mockStatic(SecurityUtil.class);
        sec.when(SecurityUtil::currentUsername).thenReturn("tester");
        lenient().when(userRepository.findByEmail("tester")).thenReturn(Optional.of(new User()));
        lenient().when(userRepository.findByEmail("system.admin@kaknnea.local")).thenReturn(Optional.of(new User()));
        lenient().when(ticketOperationLogRepository.save(any())).thenAnswer(inv -> {
            TicketOperationLog log = inv.getArgument(0);
            log.setId(1L);
            return log;
        });
        lenient().when(saleRepository.save(any(Sale.class))).thenAnswer(inv -> inv.getArgument(0));
        return sec;
    }

    private void assertNothingSavedOrLogged() {
        verify(saleRepository, never()).save(any());
        verifyNoInteractions(ticketOperationLogRepository, auditService);
    }

    private static HeldTicketDtos.SplitRequest splitOf(long lineId, String qty) {
        HeldTicketDtos.SplitLineRequest move = new HeldTicketDtos.SplitLineRequest();
        move.setLineId(lineId);
        move.setQty(new BigDecimal(qty));
        HeldTicketDtos.SplitTargetRequest target = new HeldTicketDtos.SplitTargetRequest();
        target.setNewTicketName("Split");
        target.setItems(List.of(move));
        HeldTicketDtos.SplitRequest request = new HeldTicketDtos.SplitRequest();
        request.setTargets(List.of(target));
        return request;
    }

    // ── upsert ──────────────────────────────────────────────────────────

    @Test
    void upsert_ofATicketWhoseLinesHaveHistory_isRefused_beforeAnythingOnItIsChanged() {
        SaleLine existing = line(10L, "5");
        Sale sale = ticket(100L, "HOLD", existing);
        sale.setDisplayName("Original");
        when(saleRepository.findById(100L)).thenReturn(Optional.of(sale));
        doThrow(BLOCKED).when(saleService)
                .requireNoStockOrDeliveryHistory(eq(sale.getLines()), eq("This ticket cannot be changed"));
        HeldTicketDtos.UpsertRequest request = new HeldTicketDtos.UpsertRequest();
        request.setStatus("IN_PROGRESS");
        request.setDisplayName("Changed");
        request.setItems(List.of());

        try (MockedStatic<SecurityUtil> ignored = actor()) {
            assertSame(BLOCKED, assertThrows(ApiException.class, () -> heldTicketService.upsert(request, 100L)));
        }

        assertEquals("HOLD", sale.getStatus());
        assertEquals("Original", sale.getDisplayName());
        assertEquals(1, sale.getLines().size());
        assertSame(existing, sale.getLines().get(0));
        assertNothingSavedOrLogged();
    }

    // ── softDelete ──────────────────────────────────────────────────────

    @Test
    void softDelete_ofATicketWhoseLinesHaveHistory_isRefused_andTheTicketStaysOpen() {
        Sale sale = ticket(100L, "HOLD", line(10L, "5"));
        when(saleRepository.findById(100L)).thenReturn(Optional.of(sale));
        doThrow(BLOCKED).when(saleService)
                .requireNoStockOrDeliveryHistory(eq(sale.getLines()), eq("This ticket cannot be deleted"));

        assertSame(BLOCKED, assertThrows(ApiException.class, () -> heldTicketService.softDelete(100L)));

        assertEquals("HOLD", sale.getStatus());
        assertNull(sale.getClosedReason());
        assertNothingSavedOrLogged();
        verifyNoInteractions(tableRepository);
    }

    @Test
    void softDelete_ofATicketWithoutHistory_stillVoidsIt() {
        Sale sale = ticket(100L, "HOLD", line(10L, "5"));
        when(saleRepository.findById(100L)).thenReturn(Optional.of(sale));

        try (MockedStatic<SecurityUtil> ignored = actor()) {
            heldTicketService.softDelete(100L);
        }

        assertEquals("VOID", sale.getStatus());
    }

    // ── split ───────────────────────────────────────────────────────────

    @Test
    void split_ofALineWithHistory_isRefused_beforeAnyLineIsChanged() {
        SaleLine delivered = line(10L, "5");
        SaleLine plain = line(11L, "3");
        Sale source = ticket(100L, "HOLD", delivered, plain);
        when(saleRepository.findById(100L)).thenReturn(Optional.of(source));
        doThrow(BLOCKED).when(saleService)
                .requireNoStockOrDeliveryHistory(eq(List.of(delivered)), eq("This ticket cannot be split"));

        assertSame(BLOCKED, assertThrows(ApiException.class, () -> heldTicketService.split(100L, splitOf(10L, "2"))));

        assertEquals("5", delivered.getQuantity().toPlainString(), "the source line must not have been reduced");
        assertEquals(2, source.getLines().size());
        assertEquals("HOLD", source.getStatus());
        assertNothingSavedOrLogged();
    }

    @Test
    void split_checksOnlyTheLinesItMoves_soAnUnrelatedLineWithHistoryDoesNotBlockIt() {
        SaleLine delivered = line(10L, "5"); // has history, but this split does not touch it
        SaleLine plain = line(11L, "3");
        Sale source = ticket(100L, "HOLD", delivered, plain);
        when(saleRepository.findById(100L)).thenReturn(Optional.of(source));
        when(saleRepository.save(any(Sale.class))).thenAnswer(inv -> {
            Sale s = inv.getArgument(0);
            if (s.getId() == null) {
                s.setId(900L);
            }
            return s;
        });

        try (MockedStatic<SecurityUtil> ignored = actor()) {
            heldTicketService.split(100L, splitOf(11L, "1"));
        }

        @SuppressWarnings("unchecked")
        ArgumentCaptor<List<SaleLine>> checked = ArgumentCaptor.forClass(List.class);
        verify(saleService).requireNoStockOrDeliveryHistory(checked.capture(), eq("This ticket cannot be split"));
        assertEquals(List.of(plain), checked.getValue(), "only the moved line is checked");
        assertEquals("2", plain.getQuantity().toPlainString());
    }

    // ── merge ───────────────────────────────────────────────────────────

    @Test
    void merge_withOneSourceThatHasHistory_isRefused_beforeAnySourceIsEmptied() {
        SaleLine targetLine = line(11L, "1");
        Sale target = ticket(1L, "HOLD", targetLine);
        SaleLine okLine = line(21L, "2");
        Sale okSource = ticket(2L, "HOLD", okLine);
        SaleLine historyLine = line(31L, "3");
        Sale historySource = ticket(3L, "HOLD", historyLine);
        when(saleRepository.findById(1L)).thenReturn(Optional.of(target));
        when(saleRepository.findById(2L)).thenReturn(Optional.of(okSource));
        when(saleRepository.findById(3L)).thenReturn(Optional.of(historySource));
        doThrow(BLOCKED).when(saleService)
                .requireNoStockOrDeliveryHistory(eq(historySource.getLines()), eq("These tickets cannot be merged"));
        HeldTicketDtos.MergeRequest request = new HeldTicketDtos.MergeRequest();
        request.setTargetTicketId(1L);
        request.setSourceTicketIds(List.of(2L, 3L));

        assertSame(BLOCKED, assertThrows(ApiException.class, () -> heldTicketService.merge(request)));

        // whichever source is looked at first, neither may have been touched
        assertEquals(1, target.getLines().size());
        assertEquals(List.of(okLine), okSource.getLines());
        assertEquals("HOLD", okSource.getStatus());
        assertNull(okSource.getClosedReason());
        assertEquals(List.of(historyLine), historySource.getLines());
        assertEquals("HOLD", historySource.getStatus());
        assertNothingSavedOrLogged();
    }

    // ── abandoned-draft cleanup ─────────────────────────────────────────

    private Sale oldUnpaidDraft(long id, SaleLine... lines) {
        Sale s = ticket(id, "DRAFT", lines);
        s.setPaidAmount(BigDecimal.ZERO);
        ReflectionTestUtils.setField(s, "createdAt", Instant.now().minusSeconds(7200));
        return s;
    }

    @Test
    void abandonedDraft_withStockOrDeliveryHistory_isSkipped_andTheReasonIsLogged() {
        Sale draft = oldUnpaidDraft(77L, line(10L, "5"));
        when(saleRepository.findByIdForUpdate(77L)).thenReturn(Optional.of(draft));
        when(saleService.hasStockOrDeliveryHistory(draft.getLines())).thenReturn(true);

        boolean voided = heldTicketService.autoVoidAbandonedDraft(77L, Instant.now().minusSeconds(1800));

        assertFalse(voided);
        assertEquals("DRAFT", draft.getStatus());
        assertNull(draft.getClosedReason());
        assertNothingSavedOrLogged();
        List<ILoggingEvent> warnings = logs.list.stream().filter(e -> e.getLevel() == Level.WARN).toList();
        assertEquals(1, warnings.size());
        String message = warnings.get(0).getFormattedMessage();
        assertTrue(message.contains("#77") && message.contains("stock or delivery history"), message);
    }

    @Test
    void abandonedDraft_withoutHistory_isStillVoided() {
        Sale draft = oldUnpaidDraft(78L, line(10L, "5"));
        when(saleRepository.findByIdForUpdate(78L)).thenReturn(Optional.of(draft));

        boolean voided;
        try (MockedStatic<SecurityUtil> ignored = actor()) {
            voided = heldTicketService.autoVoidAbandonedDraft(78L, Instant.now().minusSeconds(1800));
        }

        assertTrue(voided);
        assertEquals("VOID", draft.getStatus());
    }

    @Test
    void theSweep_skipsAProtectedDraft_survivesAFailure_andStillVoidsTheEligibleOne() {
        HeldTicketService service = mock(HeldTicketService.class);
        when(service.findAbandonedDraftIds(any(Instant.class))).thenReturn(List.of(1L, 2L, 3L));
        when(service.autoVoidAbandonedDraft(eq(1L), any(Instant.class))).thenReturn(false);              // protected draft: skipped
        when(service.autoVoidAbandonedDraft(eq(2L), any(Instant.class))).thenThrow(new RuntimeException("boom")); // one failure
        when(service.autoVoidAbandonedDraft(eq(3L), any(Instant.class))).thenReturn(true);               // eligible draft

        new HeldTicketStaleReleaseScheduler(service).voidAbandonedDrafts();

        verify(service, times(1)).autoVoidAbandonedDraft(eq(1L), any(Instant.class));
        verify(service, times(1)).autoVoidAbandonedDraft(eq(2L), any(Instant.class));
        verify(service, times(1)).autoVoidAbandonedDraft(eq(3L), any(Instant.class));
    }

    @Test
    void existingBehaviour_aTicketWithNoHistory_isNotAskedAnythingElse() {
        // with the guard a no-op (as for any ticket without history) a merge goes through exactly as before
        Sale target = ticket(1L, "HOLD", line(11L, "1"));
        Sale source = ticket(2L, "HOLD", line(21L, "2"));
        when(saleRepository.findById(1L)).thenReturn(Optional.of(target));
        when(saleRepository.findById(2L)).thenReturn(Optional.of(source));
        HeldTicketDtos.MergeRequest request = new HeldTicketDtos.MergeRequest();
        request.setTargetTicketId(1L);
        request.setSourceTicketIds(new ArrayList<>(List.of(2L)));

        try (MockedStatic<SecurityUtil> ignored = actor()) {
            heldTicketService.merge(request);
        }

        assertEquals(2, target.getLines().size());
        assertEquals("VOID", source.getStatus());
        verify(saleService).requireNoStockOrDeliveryHistory(source.getLines(), "These tickets cannot be merged");
        verify(saleService, never()).requireNoStockOrDeliveryHistory(eq(target.getLines()), anyString());
    }
}
