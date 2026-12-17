package com.kaknnea.pos.service;

import static org.junit.jupiter.api.Assertions.assertEquals;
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
import java.util.List;
import java.util.Optional;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;
import org.mockito.ArgumentCaptor;
import org.mockito.InjectMocks;
import org.mockito.Mock;
import org.mockito.MockedStatic;
import org.mockito.junit.jupiter.MockitoExtension;

/**
 * Database-free: {@link HeldTicketService#split} and {@link HeldTicketService#merge} against mocked repositories, focused
 * on quantity boundaries. Same construction as {@code HeldTicketServiceTest}; nothing here starts Spring or touches MySQL.
 *
 * <p>What is NOT asserted, deliberately:
 * <ul>
 *   <li>The quantity in {@code HeldTicketResponse}/{@code LineResponse}. {@code toLineResponse} still narrows it to an
 *       {@code int} (0.375 becomes 0, 0.875 becomes 1), which is the later-phase compatibility work. Every assertion here
 *       reads the saved {@link Sale}/{@link SaleLine} entities, never the response.</li>
 *   <li>Rollback of an earlier target when a later one fails: a multi-target split saves each target as it goes and relies on
 *       the surrounding transaction, which a mock cannot reproduce.</li>
 * </ul>
 *
 * <p>Stage 7: the split quantity is now validated with {@link QuantityMath} (3 decimals, per-unit whole-number rule), so
 * the tests that waited for it are enabled and none is {@link Disabled} any more.
 */
@ExtendWith(MockitoExtension.class)
class HeldTicketSplitMergeQuantityTest {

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

    private static final long SOURCE_ID = 100L;
    private static final long LINE_ID = 10L;

    @BeforeEach
    void setUp() {
        heldTicketService.setObjectMapper(new ObjectMapper());
        heldTicketService.setDefaultStaleTimeoutMinutes(30);
    }

    // ── fixtures ────────────────────────────────────────────────────────

    private static BigDecimal d(String v) {
        return new BigDecimal(v);
    }

    private static void assertValue(String expected, BigDecimal actual) {
        assertEquals(0, d(expected).compareTo(actual), "expected " + expected + " but was " + actual.toPlainString());
    }

    private static SaleLine line(Long id, long productId, String qty, String unitPrice, String discount) {
        Product product = new Product();
        product.setId(productId);
        product.setSku("SKU-" + productId);
        product.setNameEn("Product " + productId);
        SaleLine l = new SaleLine();
        l.setId(id);
        l.setProduct(product);
        l.setQuantity(d(qty));
        l.setUnitPrice(d(unitPrice));
        l.setLineDiscount(d(discount));
        l.setLineTotal(d(unitPrice).multiply(d(qty)).subtract(d(discount)));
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

    private static HeldTicketDtos.SplitRequest splitOf(long lineId, String qty) {
        HeldTicketDtos.SplitLineRequest move = new HeldTicketDtos.SplitLineRequest();
        move.setLineId(lineId);
        move.setQty(d(qty));
        HeldTicketDtos.SplitTargetRequest target = new HeldTicketDtos.SplitTargetRequest();
        target.setNewTicketName("Split");
        target.setItems(List.of(move));
        HeldTicketDtos.SplitRequest request = new HeldTicketDtos.SplitRequest();
        request.setTargets(List.of(target));
        return request;
    }

    private static HeldTicketDtos.MergeRequest mergeOf(long targetId, Long... sourceIds) {
        HeldTicketDtos.MergeRequest request = new HeldTicketDtos.MergeRequest();
        request.setTargetTicketId(targetId);
        request.setSourceTicketIds(List.of(sourceIds));
        return request;
    }

    /** Saves return their argument; a brand-new ticket gets an id, as a real insert would assign. */
    private void saveEchoesAndAssignsIds() {
        when(saleRepository.save(any(Sale.class))).thenAnswer(invocation -> {
            Sale s = invocation.getArgument(0);
            if (s.getId() == null) {
                s.setId(900L);
            }
            return s;
        });
    }

    /** A signed-in actor and a working operation log, for the success paths that record a TicketOperationLog. */
    private MockedStatic<SecurityUtil> actor() {
        MockedStatic<SecurityUtil> sec = mockStatic(SecurityUtil.class);
        sec.when(SecurityUtil::currentUsername).thenReturn("tester");
        lenient().when(userRepository.findByEmail("tester")).thenReturn(Optional.of(new User()));
        lenient().when(ticketOperationLogRepository.save(any())).thenAnswer(invocation -> {
            TicketOperationLog log = invocation.getArgument(0);
            log.setId(1L);
            return log;
        });
        return sec;
    }

    private void assertNothingWritten() {
        verify(saleRepository, never()).save(any());
        verifyNoInteractions(ticketOperationLogRepository);
    }

    // ── split: valid fractional quantities ──────────────────────────────

    @Test
    void split_fractionalQuantity_movesExactlyThatQuantity_andLeavesTheExactRemainder() {
        SaleLine sourceLine = line(LINE_ID, 5L, "1.250", "4.00", "0.00");
        Sale source = ticket(SOURCE_ID, "HOLD", sourceLine);
        when(saleRepository.findById(SOURCE_ID)).thenReturn(Optional.of(source));
        saveEchoesAndAssignsIds();

        try (MockedStatic<SecurityUtil> ignored = actor()) {
            heldTicketService.split(SOURCE_ID, splitOf(LINE_ID, "0.375"));
        }

        ArgumentCaptor<Sale> saved = ArgumentCaptor.forClass(Sale.class);
        verify(saleRepository, org.mockito.Mockito.atLeastOnce()).save(saved.capture());
        Sale created = saved.getAllValues().stream().filter(s -> s != source).findFirst().orElseThrow();
        assertEquals(1, created.getLines().size());
        SaleLine moved = created.getLines().get(0);
        assertEquals("0.375", moved.getQuantity().toPlainString(), "the moved quantity must not be rounded or rescaled");
        assertValue("1.50", moved.getLineTotal());

        assertSame(sourceLine, source.getLines().get(0), "a partial split keeps the source line");
        assertEquals("0.875", sourceLine.getQuantity().toPlainString(), "1.250 - 0.375, exactly");
        assertValue("3.50", sourceLine.getLineTotal());
        assertEquals("HOLD", source.getStatus());
        assertValue("1.50", created.getSubtotal());
        assertValue("3.50", source.getSubtotal());
    }

    @Test
    void split_fractionalQuantity_prorates_theLineDiscount_withoutLosingACent() {
        SaleLine sourceLine = line(LINE_ID, 5L, "1.250", "4.00", "0.50");
        Sale source = ticket(SOURCE_ID, "HOLD", sourceLine);
        when(saleRepository.findById(SOURCE_ID)).thenReturn(Optional.of(source));
        saveEchoesAndAssignsIds();

        try (MockedStatic<SecurityUtil> ignored = actor()) {
            heldTicketService.split(SOURCE_ID, splitOf(LINE_ID, "0.375"));
        }

        ArgumentCaptor<Sale> saved = ArgumentCaptor.forClass(Sale.class);
        verify(saleRepository, org.mockito.Mockito.atLeastOnce()).save(saved.capture());
        SaleLine moved = saved.getAllValues().stream().filter(s -> s != source).findFirst().orElseThrow()
                .getLines().get(0);

        // 0.375 / 1.250 = 0.3, so the moved share is 0.15 and the source keeps 0.35
        assertValue("0.15", moved.getLineDiscount());
        assertValue("0.35", sourceLine.getLineDiscount());
        assertValue("0.50", moved.getLineDiscount().add(sourceLine.getLineDiscount()));
        assertValue("1.35", moved.getLineTotal());
        assertValue("3.15", sourceLine.getLineTotal());
        assertValue("4.50", moved.getLineTotal().add(sourceLine.getLineTotal())); // 1.25 x 4.00 - 0.50
    }

    @Test
    void split_exactlyTheRemainingQuantity_isAccepted_andEmptiesTheSource() {
        SaleLine sourceLine = line(LINE_ID, 5L, "1.250", "4.00", "0.00");
        Sale source = ticket(SOURCE_ID, "HOLD", sourceLine);
        when(saleRepository.findById(SOURCE_ID)).thenReturn(Optional.of(source));
        saveEchoesAndAssignsIds();

        try (MockedStatic<SecurityUtil> ignored = actor()) {
            heldTicketService.split(SOURCE_ID, splitOf(LINE_ID, "1.250"));
        }

        ArgumentCaptor<Sale> saved = ArgumentCaptor.forClass(Sale.class);
        verify(saleRepository, org.mockito.Mockito.atLeastOnce()).save(saved.capture());
        SaleLine moved = saved.getAllValues().stream().filter(s -> s != source).findFirst().orElseThrow()
                .getLines().get(0);
        assertEquals("1.250", moved.getQuantity().toPlainString());
        assertTrue(source.getLines().isEmpty(), "moving the whole line leaves the source with no lines");
        assertEquals("VOID", source.getStatus());
    }

    // ── split: rejected quantities leave nothing behind ─────────────────

    @Test
    void split_quantityGreaterThanTheRemainingQuantity_isRejected_atTheSmallestOvershoot() {
        SaleLine sourceLine = line(LINE_ID, 5L, "1.250", "4.00", "0.50");
        Sale source = ticket(SOURCE_ID, "HOLD", sourceLine);
        when(saleRepository.findById(SOURCE_ID)).thenReturn(Optional.of(source));

        ApiException e = assertThrows(ApiException.class,
                () -> heldTicketService.split(SOURCE_ID, splitOf(LINE_ID, "1.251")));

        assertTrue(e.getMessage().contains("Invalid split quantity"), e.getMessage());
        assertSourceUntouched(source, sourceLine, "1.250", "0.50", "4.50");
        assertNothingWritten();
    }

    @ParameterizedTest
    @ValueSource(strings = {"0", "0.000", "-0.001", "-1", "-0.375"})
    void split_zeroOrNegativeQuantity_isRejected_andNothingChanges(String qty) {
        SaleLine sourceLine = line(LINE_ID, 5L, "1.250", "4.00", "0.50");
        Sale source = ticket(SOURCE_ID, "HOLD", sourceLine);
        when(saleRepository.findById(SOURCE_ID)).thenReturn(Optional.of(source));

        assertThrows(ApiException.class, () -> heldTicketService.split(SOURCE_ID, splitOf(LINE_ID, qty)));

        assertSourceUntouched(source, sourceLine, "1.250", "0.50", "4.50");
        assertNothingWritten();
    }

    @Test
    void split_unknownLine_isRejected_andNothingChanges() {
        SaleLine sourceLine = line(LINE_ID, 5L, "1.250", "4.00", "0.00");
        Sale source = ticket(SOURCE_ID, "HOLD", sourceLine);
        when(saleRepository.findById(SOURCE_ID)).thenReturn(Optional.of(source));

        assertThrows(ApiException.class, () -> heldTicketService.split(SOURCE_ID, splitOf(999L, "0.375")));

        assertSourceUntouched(source, sourceLine, "1.250", "0.00", "5.00");
        assertNothingWritten();
    }

    /**
     * A split quantity follows the same rule as every user-entered quantity: more than {@value QuantityMath#ENTRY_SCALE}
     * decimal places is rejected (never rounded), saving nothing.
     */
    @ParameterizedTest
    @ValueSource(strings = {"0.3751", "0.0001", "0.0005"})
    void split_moreThanThreeDecimalPlaces_isRejected_neverRounded(String qty) {
        SaleLine sourceLine = line(LINE_ID, 5L, "1.250", "4.00", "0.50");
        Sale source = ticket(SOURCE_ID, "HOLD", sourceLine);
        when(saleRepository.findById(SOURCE_ID)).thenReturn(Optional.of(source));
        // lenient: unused once validation rejects first; today it lets the split run on to its (wrong) success
        lenient().when(saleRepository.save(any(Sale.class))).thenAnswer(invocation -> {
            Sale s = invocation.getArgument(0);
            if (s.getId() == null) {
                s.setId(900L);
            }
            return s;
        });

        try (MockedStatic<SecurityUtil> ignored = actor()) {
            assertThrows(ApiException.class, () -> heldTicketService.split(SOURCE_ID, splitOf(LINE_ID, qty)));
        }

        assertSourceUntouched(source, sourceLine, "1.250", "0.50", "4.50");
        assertNothingWritten();
    }

    // ── merge ───────────────────────────────────────────────────────────

    @Test
    void merge_fractionalQuantities_arriveOnTheTarget_withoutTruncationOrRounding() {
        Sale target = ticket(1L, "HOLD", line(11L, 5L, "0.500", "2.00", "0.00"));
        Sale sourceA = ticket(2L, "HOLD", line(21L, 5L, "0.375", "2.00", "0.00"));
        Sale sourceB = ticket(3L, "HOLD", line(31L, 6L, "1.250", "2.00", "0.00"));
        when(saleRepository.findById(1L)).thenReturn(Optional.of(target));
        when(saleRepository.findById(2L)).thenReturn(Optional.of(sourceA));
        when(saleRepository.findById(3L)).thenReturn(Optional.of(sourceB));
        when(saleRepository.save(any(Sale.class))).thenAnswer(invocation -> invocation.getArgument(0));

        try (MockedStatic<SecurityUtil> ignored = actor()) {
            heldTicketService.merge(mergeOf(1L, 2L, 3L));
        }

        // order of the two sources is unspecified (a HashSet), so compare as a sorted list
        List<String> quantities = target.getLines().stream()
                .map(l -> l.getQuantity().toPlainString())
                .sorted()
                .toList();
        assertEquals(List.of("0.375", "0.500", "1.250"), quantities,
                "merge copies each quantity exactly; it must not truncate to an integer or round");
        assertValue("4.25", target.getSubtotal()); // 1.00 + 0.75 + 2.50

        for (Sale source : List.of(sourceA, sourceB)) {
            assertTrue(source.getLines().isEmpty());
            assertEquals("VOID", source.getStatus());
            assertEquals("MERGED", source.getClosedReason());
        }
    }

    @Test
    void merge_ofAnIneligibleSource_isRejected_andTheTargetIsNotChanged() {
        SaleLine targetLine = line(11L, 5L, "0.500", "2.00", "0.00");
        Sale target = ticket(1L, "HOLD", targetLine);
        target.setSubtotal(d("1.00"));
        Sale paidSource = ticket(2L, "PAID", line(21L, 5L, "0.375", "2.00", "0.00"));
        when(saleRepository.findById(1L)).thenReturn(Optional.of(target));
        when(saleRepository.findById(2L)).thenReturn(Optional.of(paidSource));

        ApiException e = assertThrows(ApiException.class, () -> heldTicketService.merge(mergeOf(1L, 2L)));

        assertTrue(e.getMessage().contains("not open"), e.getMessage());
        assertEquals(1, target.getLines().size());
        assertSame(targetLine, target.getLines().get(0));
        assertEquals("0.500", targetLine.getQuantity().toPlainString());
        assertValue("1.00", target.getSubtotal());
        assertEquals("HOLD", target.getStatus());
        assertEquals(1, paidSource.getLines().size(), "the rejected source keeps its line");
        assertEquals("PAID", paidSource.getStatus());
        assertNothingWritten();
    }

    @Test
    void merge_withNoSourceOtherThanTheTarget_isRejected_andTheTargetIsNotChanged() {
        SaleLine targetLine = line(11L, 5L, "0.500", "2.00", "0.00");
        Sale target = ticket(1L, "HOLD", targetLine);
        when(saleRepository.findById(1L)).thenReturn(Optional.of(target));

        assertThrows(ApiException.class, () -> heldTicketService.merge(mergeOf(1L, 1L)));

        assertEquals(1, target.getLines().size());
        assertEquals("0.500", targetLine.getQuantity().toPlainString());
        assertNothingWritten();
    }

    // ── legacy (integer) response for whole-number quantities ───────────

    /**
     * Old clients parse {@code qty} as an integer. For a whole-number quantity, however it is scaled in storage, the
     * response must keep giving that integer. This pins only the whole-number path that exists today; it says nothing about
     * fractional quantities, which the response cannot yet express (see the class comment).
     */
    @ParameterizedTest
    @ValueSource(strings = {"2", "2.0", "2.00", "2.000"})
    void list_aWholeNumberQuantity_isStillReturnedAsAnIntegerQty(String qty) {
        Sale sale = ticket(SOURCE_ID, "HOLD", line(LINE_ID, 5L, qty, "4.00", "0.00"));
        when(saleRepository.findOpenTickets(any())).thenReturn(List.of(sale));

        List<HeldTicketDtos.HeldTicketResponse> tickets = heldTicketService.list(null, null, null);

        assertEquals(Integer.valueOf(2), tickets.get(0).getItems().get(0).getQty());
        assertEquals(Integer.valueOf(2), tickets.get(0).getCart().get(0).getQty());
    }

    // ── shared assertions ───────────────────────────────────────────────

    private static void assertSourceUntouched(Sale source, SaleLine sourceLine, String qty, String discount,
            String total) {
        assertEquals(1, source.getLines().size(), "the source must keep its line");
        assertSame(sourceLine, source.getLines().get(0));
        assertEquals(qty, sourceLine.getQuantity().toPlainString());
        assertValue(discount, sourceLine.getLineDiscount());
        assertValue(total, sourceLine.getLineTotal());
        assertEquals("HOLD", source.getStatus());
        assertEquals(null, source.getClosedReason());
    }
}
