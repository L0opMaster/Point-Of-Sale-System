package com.kaknnea.pos.service;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.kaknnea.pos.domain.Payment;
import com.kaknnea.pos.domain.PaymentMethod;
import com.kaknnea.pos.domain.Register;
import com.kaknnea.pos.domain.Shift;
import com.kaknnea.pos.dto.ReportDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.CashEventRepository;
import com.kaknnea.pos.repository.PaymentMethodRepository;
import com.kaknnea.pos.repository.PaymentRepository;
import com.kaknnea.pos.repository.RegisterRepository;
import com.kaknnea.pos.repository.SaleCreditReturnRepository;
import com.kaknnea.pos.repository.SaleRepository;
import com.kaknnea.pos.repository.ShiftRepository;
import com.kaknnea.pos.repository.ShiftZReportRepository;
import com.kaknnea.pos.repository.StoreRepository;
import com.kaknnea.pos.util.BusinessTime;
import org.springframework.data.domain.PageRequest;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

import java.math.BigDecimal;
import java.time.Instant;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import java.util.TreeMap;

/**
 * The Daily Report's financial attribution: what happened on ONE business date, with every kind of money or activity
 * kept in its own ledger and dated by ITS OWN event.
 *
 * <pre>
 *   Sales activity    Sale.completedAt   owned by Sale.shift           (when the ticket became a sale; never created_at)
 *   Money received    Payment.createdAt  owned by Payment.shift        (the shift that RECEIVED the money)
 *   Refunds           Payment.createdAt  owned by Payment.shift        (negative REFUNDED rows, the refund's own method)
 *   Repayments        Payment.createdAt  owned by Payment.shift        (payments carrying a credit allocation)
 *   Credit returns    SaleCreditReturn.createdAt  owned by the processing shift
 *   Cash movement     CashEvent.createdAt         owned by CashEvent.shift (the signed ledger, never rebuilt from payments)
 * </pre>
 *
 * Shift -> Register -> Store is the only hierarchy. A row with no shift (legacy data) is reported as unassigned: it is
 * never given an invented register or store. Opening, counted and expected cash are per-shift facts, live only in a
 * shift's {@code reconciliation} block, and are never summed.
 *
 * <p><b>Filters</b> (all optional): storeId, registerId and shiftId select by the OWNING shift of each ledger, so
 * {@code shiftId} means "activity owned by this shift" - the sales it created AND the money it received - never "the
 * money for the sales it created". A payment-method filter applies only to the money sections (see
 * {@link ReportDtos.DailyFilterSemantics}); sales are not attributable to one method and are never filtered by it.
 *
 * <p>Everything is read-only and works from grouped aggregate queries and one scalar row query for shifts (no Shift or
 * User entities are loaded, so no roles and no per-opener queries), so a sale with several payments or lines can never
 * multiply and the query count does not grow with the number of shifts, openers or sales.
 *
 * <p>The date is the business day in Asia/Phnom_Penh: [start of the date, start of the next date) via {@link BusinessTime}.
 */
@Service
@Transactional(readOnly = true)
public class DailyFinancialReportService {

    /**
     * Statuses that are sales activity. A refund or a credit return does not remove a sale from the day it was made, so
     * the refunded states stay in; DRAFT / HOLD / IN_PROGRESS are not sales yet and VOID is a cancelled ticket.
     */
    public static final Set<String> SALE_STATUSES = Set.of("PAID", "CREDIT", "PARTIALLY_REFUNDED", "REFUNDED");

    /** The ledger events that ARE payments: the only cash movement a payment-method filter can speak about. */
    private static final Set<String> PAYMENT_CASH_TYPES = Set.of("SALE_CASH", "CASH_REPAYMENT", "REFUND_CASH");

    /** Optional narrowing. Null means "everything". */
    public record Filter(Long storeId, Long registerId, Long shiftId, String paymentMethod) {
        public static final Filter NONE = new Filter(null, null, null, null);

        /** A store / register / shift filter: it narrows the ORGANISATIONAL scope (a method filter does not). */
        boolean narrowsScope() {
            return storeId != null || registerId != null || shiftId != null;
        }
    }

    private final SaleRepository saleRepository;
    private final PaymentRepository paymentRepository;
    private final CashEventRepository cashEventRepository;
    private final SaleCreditReturnRepository creditReturnRepository;
    private final ShiftRepository shiftRepository;
    private final ShiftZReportRepository zReportRepository;
    private final StoreRepository storeRepository;
    private final RegisterRepository registerRepository;
    private final PaymentMethodRepository paymentMethodRepository;
    private final ShiftCashService shiftCashService;
    private final ObjectMapper objectMapper;

    public DailyFinancialReportService(SaleRepository saleRepository, PaymentRepository paymentRepository,
            CashEventRepository cashEventRepository, SaleCreditReturnRepository creditReturnRepository,
            ShiftRepository shiftRepository, ShiftZReportRepository zReportRepository, StoreRepository storeRepository,
            RegisterRepository registerRepository, PaymentMethodRepository paymentMethodRepository,
            ShiftCashService shiftCashService, ObjectMapper objectMapper) {
        this.saleRepository = saleRepository;
        this.paymentRepository = paymentRepository;
        this.cashEventRepository = cashEventRepository;
        this.creditReturnRepository = creditReturnRepository;
        this.shiftRepository = shiftRepository;
        this.zReportRepository = zReportRepository;
        this.storeRepository = storeRepository;
        this.registerRepository = registerRepository;
        this.paymentMethodRepository = paymentMethodRepository;
        this.shiftCashService = shiftCashService;
        this.objectMapper = objectMapper;
    }

    public ReportDtos.DailyFinancials build(LocalDate date) {
        return build(date, Filter.NONE);
    }

    public ReportDtos.DailyFinancials build(LocalDate date, Filter requested) {
        Resolved filter = resolve(requested);
        Instant start = BusinessTime.startOfDay(date);
        Instant end = BusinessTime.endExclusive(date);
        // Payment.createdAt is a stored LocalDateTime: queried with the matching stored bounds (BusinessTime knows the zone).
        LocalDateTime storedStart = BusinessTime.startOfDayStored(date);
        LocalDateTime storedEnd = BusinessTime.endExclusiveStored(date);
        String method = filter.method();

        // One accumulator per owning shift; the null key is the "no shift" (unassigned) bucket.
        Map<Long, Acc> byShift = new HashMap<>();

        for (Object[] r : saleRepository.dailySalesByShift(start, end, SALE_STATUSES)) {
            ReportDtos.DailySales s = acc(byShift, id(r[0])).totals.getSales();
            s.setSalesCount(num(r[1]));
            s.setSubtotal(dec(r[2]));
            s.setDiscounts(dec(r[3]));
            s.setTax(dec(r[4]));
            s.setCharges(dec(r[5]));
            s.setTotalSales(dec(r[6]));
            s.setSalesBeforeTax(s.getTotalSales().subtract(s.getTax()));
            s.setCreditSalesCount(num(r[7]));
            s.setCreditSales(dec(r[8]));
            s.setLateCompletionCount(num(r[9]));
            s.setLateCompletionTotal(dec(r[10]));
            s.setCompletedAfterShiftClose(s.getLateCompletionCount() > 0);
        }
        for (Object[] r : paymentRepository.dailyReceivedByShiftMethod(storedStart, storedEnd,
                List.of(Payment.PaymentStatus.COMPLETED, Payment.PaymentStatus.REFUNDED))) {
            addMethod(acc(byShift, id(r[0])).received, r);
        }
        for (Object[] r : paymentRepository.dailyRefundsByShiftMethod(storedStart, storedEnd, Payment.PaymentStatus.REFUNDED)) {
            addMethod(acc(byShift, id(r[0])).refunds, r);
        }
        for (Object[] r : paymentRepository.dailyRepaymentsByShiftMethod(storedStart, storedEnd, Payment.PaymentStatus.COMPLETED)) {
            addMethod(acc(byShift, id(r[0])).repayments, r);
        }
        for (Object[] r : creditReturnRepository.dailyByShift(start, end)) {
            ReportDtos.DailyCreditReturns c = acc(byShift, id(r[0])).totals.getCreditReturns();
            ReportDtos.DailyCreditReturnSource src = new ReportDtos.DailyCreditReturnSource();
            src.setSource(String.valueOf(r[1]));
            src.setDatePrecision(datePrecision(src.getSource()));
            src.setCount(num(r[2]));
            src.setReturnedAmount(dec(r[3]));
            src.setReturnedTax(dec(r[4]));
            src.setCashRefunded(dec(r[5]));
            // the totals are the plain sums of the per-source rows: the amounts are exactly what they were before
            c.setCount(c.getCount() + src.getCount());
            c.setReturnedAmount(c.getReturnedAmount().add(src.getReturnedAmount()));
            c.setReturnedTax(c.getReturnedTax().add(src.getReturnedTax()));
            c.setCashRefunded(c.getCashRefunded().add(src.getCashRefunded()));
            c.setBySource(mergeSources(c.getBySource(), List.of(src)));
        }
        for (Object[] r : cashEventRepository.dailyMovementByShiftType(start, end, ShiftCashService.DRAWER_TYPES)) {
            String type = String.valueOf(r[1]);
            // Under a payment-method filter the cash ledger can only speak for CASH, and only for the events that ARE
            // payments (a sale, a repayment, a refund); manual drawer events belong to no payment method.
            if (method != null && !("CASH".equals(method) && PAYMENT_CASH_TYPES.contains(type))) {
                continue;
            }
            ReportDtos.DailyCashMovement m = acc(byShift, id(r[0])).totals.getCashMovement();
            BigDecimal amount = dec(r[2]);
            switch (type) {
                case "SALE_CASH" -> m.setSaleCash(amount);
                case "CASH_REPAYMENT" -> m.setCashRepayments(amount);
                case "REFUND_CASH" -> m.setCashRefunds(amount);
                case "CASH_IN" -> m.setCashIn(amount);
                case "PAID_IN" -> m.setPaidIn(amount);
                case "CASH_OUT" -> m.setCashOut(amount);
                case "PAID_OUT" -> m.setPaidOut(amount);
                default -> { }
            }
        }

        // ── the shifts to list: one scalar query, then reasons, scope, reconciliation ───────────────────────────────
        Set<Long> activeIds = new HashSet<>();
        byShift.keySet().stream().filter(k -> k != null).forEach(activeIds::add);
        List<ShiftRow> candidates = new ArrayList<>();
        for (Object[] r : shiftRepository.dailyShiftRows(activeIds.isEmpty() ? List.of(-1L) : activeIds, start, end)) {
            candidates.add(new ShiftRow(r));
        }
        List<Long> closedIds = candidates.stream().filter(c -> "CLOSED".equals(c.status)).map(c -> c.id).toList();
        Map<Long, Snapshot> zSnapshots = new HashMap<>();
        if (!closedIds.isEmpty()) {
            for (Object[] r : zReportRepository.snapshotsForShifts(closedIds)) {
                zSnapshots.put(((Number) r[0]).longValue(), parseSnapshot((String) r[2], (String) r[1]));
            }
        }
        for (ShiftRow c : candidates) {
            if ("PENDING_APPROVAL".equals(c.status) && c.pendingSnapshot != null && !c.pendingSnapshot.isBlank()) {
                zSnapshots.put(c.id, parseSnapshot(c.pendingSnapshot, null));
            }
        }

        List<ShiftRow> shown = new ArrayList<>();
        for (ShiftRow c : candidates) {
            Snapshot snap = zSnapshots.get(c.id);
            if (activeIds.contains(c.id)) {
                c.reasons.add("ACTIVITY");
            }
            if (in(c.openedAt, start, end)) {
                c.reasons.add("OPENED");
            }
            if (in(c.closedAt, start, end)) {
                c.reasons.add("CLOSED");
            }
            if (in(c.approvedAt, start, end)) {
                c.reasons.add("APPROVED");
            }
            if (snap != null && in(snap.countedAt, start, end)) {
                c.reasons.add("COUNTED");
            }
            if (!c.reasons.isEmpty()) {
                shown.add(c);
            }
        }

        // Late completion for shifts whose count time is not their closed_at: waiting for approval, or approved after a
        // pending count. One small query, compared with each shift's own count time (kept in its snapshot).
        List<Long> countedElsewhere = shown.stream()
                .filter(c -> "PENDING_APPROVAL".equals(c.status) || ("CLOSED".equals(c.status) && c.approvedAt != null))
                .map(c -> c.id).toList();
        if (!countedElsewhere.isEmpty()) {
            Map<Long, Instant> countedAt = new HashMap<>();
            for (ShiftRow c : shown) {
                Snapshot snap = zSnapshots.get(c.id);
                countedAt.put(c.id, snap != null && snap.countedAt != null ? snap.countedAt : c.closedAt);
            }
            for (Object[] r : saleRepository.dailyCompletedForShifts(start, end, SALE_STATUSES, countedElsewhere)) {
                Long sid = ((Number) r[0]).longValue();
                Instant threshold = countedAt.get(sid);
                Instant completed = (Instant) r[1];
                if (threshold != null && completed != null && completed.isAfter(threshold)) {
                    ReportDtos.DailySales s = acc(byShift, sid).totals.getSales();
                    s.setLateCompletionCount(s.getLateCompletionCount() + 1);
                    s.setLateCompletionTotal(s.getLateCompletionTotal().add(dec(r[2])));
                    s.setCompletedAfterShiftClose(true);
                }
            }
        }

        // Live reconciliation of the OPEN shifts: ledger sums for all of them in ONE query.
        Map<Long, BigDecimal> openingOfOpen = new HashMap<>();
        for (ShiftRow c : shown) {
            if ("OPEN".equals(c.status)) {
                openingOfOpen.put(c.id, c.openingCash);
            }
        }
        Map<Long, BigDecimal> liveExpected = shiftCashService.expectedCashByShift(openingOfOpen);

        // ── assemble: store -> register -> shift ─────────────────────────────────────────────────────────────────────
        ReportDtos.DailyFinancials out = new ReportDtos.DailyFinancials();
        out.setDate(date.toString());
        out.setTimezone(BusinessTime.ZONE.getId());
        out.setFilters(filter.echo(date));
        out.setFilterSemantics(filter.semantics());

        Map<Long, ReportDtos.DailyStore> stores = new TreeMap<>();
        Map<Long, ReportDtos.DailyRegister> registers = new HashMap<>();
        ReportDtos.DailyUnassigned unassigned = new ReportDtos.DailyUnassigned();
        unassigned.setTotals(new ReportDtos.DailyTotals());
        ReportDtos.DailyTotals grand = new ReportDtos.DailyTotals();

        shown.sort(Comparator.comparing((ShiftRow c) -> c.openedAt, Comparator.nullsLast(Comparator.naturalOrder()))
                .thenComparing(c -> c.id));
        for (ShiftRow c : shown) {
            Long storeId = c.storeId();
            if (!filter.passes(c.id, c.registerId, storeId)) {
                byShift.remove(c.id);
                continue;
            }
            Acc acc = byShift.remove(c.id);
            if (acc == null) {
                acc = new Acc(); // listed (opened / counted / closed on the date) but no financial event on it
            }
            ReportDtos.DailyTotals totals = finish(acc, true, method);
            ReportDtos.DailyShift row = shiftRow(c, totals, zSnapshots.get(c.id), liveExpected.get(c.id), start, end);
            if (storeId == null) {
                unassigned.getShifts().add(row);
                merge(grand, totals);
            } else {
                ReportDtos.DailyStore st = stores.computeIfAbsent(storeId, k -> newStore(c));
                if (c.registerId == null) {
                    st.getShiftsWithoutRegister().add(row);
                } else {
                    registers.computeIfAbsent(c.registerId, k -> {
                        ReportDtos.DailyRegister dr = newRegister(c);
                        st.getRegisters().add(dr);
                        return dr;
                    }).getShifts().add(row);
                    merge(registers.get(c.registerId).getTotals(), totals);
                }
                merge(st.getTotals(), totals);
                merge(grand, totals);
            }
        }

        // Whatever is left has no listed shift: the null key is the legacy "no shift" bucket. It is NEVER given a store or
        // register. Under a store / register / shift filter it is outside the selected scope: still shown, never summed.
        ReportDtos.DailyTotals noShift = new ReportDtos.DailyTotals();
        for (Map.Entry<Long, Acc> e : byShift.entrySet()) {
            if (e.getKey() == null || !filter.narrowsScope()) {
                // a shift id that no longer resolves would be a data error: it stays visible here rather than vanishing
                merge(noShift, finish(e.getValue(), e.getKey() != null, method));
            }
        }
        unassigned.setTotals(noShift);
        boolean outside = filter.narrowsScope();
        unassigned.setScope(outside ? "OUTSIDE_SELECTED_SCOPE" : "INCLUDED");
        unassigned.setIncludedInTotals(!outside);
        if (!outside) {
            merge(grand, noShift);
        }

        stores.values().forEach(st -> st.getRegisters().sort(Comparator.comparing(
                ReportDtos.DailyRegister::getCode, Comparator.nullsLast(Comparator.naturalOrder()))));
        out.getStores().addAll(stores.values());
        out.setUnassigned(unassigned);
        out.setTotals(grand);
        return out;
    }

    /** How exactly the date of a credit return is known, by the way it was recorded. */
    private static String datePrecision(String source) {
        return switch (source) {
            case "LIVE", "BACKFILL_AUDIT" -> "EXACT";
            case "BACKFILL_UNDATED" -> "SALE_DAY_FALLBACK";
            default -> "UNKNOWN";
        };
    }

    private static List<ReportDtos.DailyCreditReturnSource> mergeSources(List<ReportDtos.DailyCreditReturnSource> a,
            List<ReportDtos.DailyCreditReturnSource> b) {
        Map<String, ReportDtos.DailyCreditReturnSource> by = new TreeMap<>();
        for (ReportDtos.DailyCreditReturnSource x : a) {
            by.put(x.getSource(), copy(x));
        }
        for (ReportDtos.DailyCreditReturnSource x : b) {
            ReportDtos.DailyCreditReturnSource m = by.computeIfAbsent(x.getSource(), k -> {
                ReportDtos.DailyCreditReturnSource n = new ReportDtos.DailyCreditReturnSource();
                n.setSource(x.getSource());
                n.setDatePrecision(x.getDatePrecision());
                return n;
            });
            m.setCount(m.getCount() + x.getCount());
            m.setReturnedAmount(m.getReturnedAmount().add(x.getReturnedAmount()));
            m.setReturnedTax(m.getReturnedTax().add(x.getReturnedTax()));
            m.setCashRefunded(m.getCashRefunded().add(x.getCashRefunded()));
        }
        return new ArrayList<>(by.values());
    }

    private static ReportDtos.DailyCreditReturnSource copy(ReportDtos.DailyCreditReturnSource x) {
        ReportDtos.DailyCreditReturnSource n = new ReportDtos.DailyCreditReturnSource();
        n.setSource(x.getSource());
        n.setDatePrecision(x.getDatePrecision());
        n.setCount(x.getCount());
        n.setReturnedAmount(x.getReturnedAmount());
        n.setReturnedTax(x.getReturnedTax());
        n.setCashRefunded(x.getCashRefunded());
        return n;
    }

    /** The legacy flat shift list of the Daily Report, derived from the same tree (day slices, not all-time figures). */
    public List<ReportDtos.ShiftSummary> shiftSummaries(ReportDtos.DailyFinancials f) {
        List<ReportDtos.ShiftSummary> rows = new ArrayList<>();
        for (ReportDtos.DailyStore st : f.getStores()) {
            for (ReportDtos.DailyRegister reg : st.getRegisters()) {
                reg.getShifts().forEach(s -> rows.add(summary(s, st, reg)));
            }
            st.getShiftsWithoutRegister().forEach(s -> rows.add(summary(s, st, null)));
        }
        f.getUnassigned().getShifts().forEach(s -> rows.add(summary(s, null, null)));
        rows.sort(Comparator.comparing(ReportDtos.ShiftSummary::getOpenedAt, Comparator.nullsLast(Comparator.naturalOrder()))
                .thenComparing(ReportDtos.ShiftSummary::getShiftId));
        return rows;
    }

    /** Top products of the sales completed on the date; when a store / register / shift filter is on, only the in-scope shifts' sales. */
    public List<ReportDtos.TopProduct> topProducts(LocalDate date, ReportDtos.DailyFinancials f) {
        Instant start = BusinessTime.startOfDay(date);
        Instant end = BusinessTime.endExclusive(date);
        List<Object[]> rows;
        if (narrowed(f)) {
            List<Long> ids = scopeShiftIds(f);
            if (ids.isEmpty()) {
                return new ArrayList<>();
            }
            rows = saleRepository.dailyTopProductsForShifts(start, end, SALE_STATUSES, ids, PageRequest.of(0, 10));
        } else {
            rows = saleRepository.dailyTopProducts(start, end, SALE_STATUSES, PageRequest.of(0, 10));
        }
        List<ReportDtos.TopProduct> out = new ArrayList<>();
        for (Object[] r : rows) {
            ReportDtos.TopProduct tp = new ReportDtos.TopProduct();
            tp.setProductId(((Number) r[0]).longValue());
            tp.setNameEn((String) r[1]);
            tp.setNameKm((String) r[2]);
            tp.setQuantity(dec(r[3]));
            tp.setTotal(dec(r[4]));
            out.add(tp);
        }
        return out;
    }

    public List<ReportDtos.TopProduct> topProducts(LocalDate date) {
        return topProducts(date, null);
    }

    public List<ReportDtos.CashierPerformance> cashiers(LocalDate date, ReportDtos.DailyFinancials f) {
        Instant start = BusinessTime.startOfDay(date);
        Instant end = BusinessTime.endExclusive(date);
        List<Object[]> rows;
        if (narrowed(f)) {
            List<Long> ids = scopeShiftIds(f);
            if (ids.isEmpty()) {
                return new ArrayList<>();
            }
            rows = saleRepository.dailyByCreatorForShifts(start, end, SALE_STATUSES, ids);
        } else {
            rows = saleRepository.dailyByCreator(start, end, SALE_STATUSES);
        }
        List<ReportDtos.CashierPerformance> out = new ArrayList<>();
        for (Object[] r : rows) {
            ReportDtos.CashierPerformance p = new ReportDtos.CashierPerformance();
            p.setCashierId(((Number) r[0]).longValue());
            p.setCashierName((String) r[1]);
            p.setSalesCount(num(r[2]));
            p.setSalesTotal(dec(r[3]));
            out.add(p);
        }
        return out;
    }

    public List<ReportDtos.CashierPerformance> cashiers(LocalDate date) {
        return cashiers(date, null);
    }

    private static boolean narrowed(ReportDtos.DailyFinancials f) {
        return f != null && f.getFilters() != null && (f.getFilters().getStoreId() != null
                || f.getFilters().getRegisterId() != null || f.getFilters().getShiftId() != null);
    }

    /** The ids of the shifts the report kept in scope, read back from the tree itself. */
    private static List<Long> scopeShiftIds(ReportDtos.DailyFinancials f) {
        List<Long> ids = new ArrayList<>();
        for (ReportDtos.DailyStore st : f.getStores()) {
            st.getRegisters().forEach(r -> r.getShifts().forEach(s -> ids.add(s.getShiftId())));
            st.getShiftsWithoutRegister().forEach(s -> ids.add(s.getShiftId()));
        }
        f.getUnassigned().getShifts().forEach(s -> ids.add(s.getShiftId()));
        return ids;
    }

    // ── filter validation ────────────────────────────────────────────────────────────────────────────────────────

    /** A validated, normalised filter. Unknown ids are 404, inconsistent combinations and unknown methods are 400. */
    private final class Resolved {
        private final Filter raw;
        private final String method;
        private final Long storeId;
        private final Long registerId;
        private final Long shiftId;

        Resolved(Filter raw, String method) {
            this.raw = raw;
            this.method = method;
            this.storeId = raw.storeId();
            this.registerId = raw.registerId();
            this.shiftId = raw.shiftId();
        }

        String method() {
            return method;
        }

        boolean narrowsScope() {
            return raw.narrowsScope();
        }

        boolean passes(Long shift, Long register, Long store) {
            if (shiftId != null && !shiftId.equals(shift)) {
                return false;
            }
            if (registerId != null && !registerId.equals(register)) {
                return false;
            }
            return storeId == null || storeId.equals(store);
        }

        ReportDtos.DailyFilters echo(LocalDate date) {
            ReportDtos.DailyFilters f = new ReportDtos.DailyFilters();
            f.setDate(date.toString());
            f.setTimezone(BusinessTime.ZONE.getId());
            f.setStoreId(storeId);
            f.setRegisterId(registerId);
            f.setShiftId(shiftId);
            f.setPaymentMethod(method);
            return f;
        }

        ReportDtos.DailyFilterSemantics semantics() {
            if (method == null) {
                return null;
            }
            ReportDtos.DailyFilterSemantics s = new ReportDtos.DailyFilterSemantics();
            s.setSales("NOT_ATTRIBUTABLE");
            s.setPayments("FILTERED");
            s.setRefunds("FILTERED");
            s.setRepayments("FILTERED");
            // a credit return is a reduction of debt; the money handed back (if any) is a refund row, which IS filtered
            s.setCreditReturns("NOT_ATTRIBUTABLE");
            s.setCashMovement("CASH".equals(method) ? "PAYMENT_EVENTS_ONLY" : "EMPTY_FOR_METHOD");
            return s;
        }
    }

    private Resolved resolve(Filter f) {
        if (f == null) {
            f = Filter.NONE;
        }
        Long storeId = f.storeId();
        Long registerId = f.registerId();
        if (storeId != null && !storeRepository.existsById(storeId)) {
            throw new ResponseStatusException(HttpStatus.NOT_FOUND, "Store not found");
        }
        if (registerId != null) {
            Register register = registerRepository.findById(registerId)
                    .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, "Register not found"));
            if (storeId != null && !storeId.equals(register.getStore().getId())) {
                throw new ApiException("Register " + registerId + " does not belong to store " + storeId);
            }
        }
        if (f.shiftId() != null) {
            Shift shift = shiftRepository.findById(f.shiftId())
                    .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, "Shift not found"));
            Long shiftRegister = shift.getRegister() == null ? null : shift.getRegister().getId();
            Long shiftStore = shift.getRegister() != null && shift.getRegister().getStore() != null
                    ? shift.getRegister().getStore().getId()
                    : (shift.getStore() == null ? null : shift.getStore().getId());
            if (registerId != null && !registerId.equals(shiftRegister)) {
                throw new ApiException("Shift " + f.shiftId() + " does not belong to register " + registerId);
            }
            if (storeId != null && !storeId.equals(shiftStore)) {
                throw new ApiException("Shift " + f.shiftId() + " does not belong to store " + storeId);
            }
        }
        String method = null;
        if (f.paymentMethod() != null && !f.paymentMethod().isBlank()) {
            method = normalizeMethod(f.paymentMethod());
            if (!knownMethods().contains(method)) {
                throw new ApiException("Unsupported payment method: " + f.paymentMethod());
            }
        }
        return new Resolved(f, method);
    }

    /**
     * The payment methods the system actually has: what a sale payment can store, the Payment.PaymentMethod enum, and every
     * method configured in Settings. Nothing is invented here.
     */
    private Set<String> knownMethods() {
        Set<String> known = new HashSet<>(Set.of("CASH", "KHQR", "ABA", "WING", "CARD", "BANK_TRANSFER"));
        for (Payment.PaymentMethod m : Payment.PaymentMethod.values()) {
            known.add(normalizeMethod(m.name()));
        }
        for (PaymentMethod m : paymentMethodRepository.findAll()) {
            if (m.getCode() != null) {
                known.add(normalizeMethod(m.getCode()));
            }
        }
        return known;
    }

    /** The same aliases SaleService applies when it STORES a payment's method, so a filter matches what is stored. */
    static String normalizeMethod(String raw) {
        String m = raw.trim().toUpperCase(Locale.US);
        return switch (m) {
            case "KHQR", "ABA_KHQR" -> "KHQR";
            case "ABA", "ABA_PAY" -> "ABA";
            case "CARD", "CREDIT_CARD", "DEBIT_CARD" -> "CARD";
            default -> m;
        };
    }

    // ── assembly helpers ─────────────────────────────────────────────────────────────────────────────────────────

    /** Raw rows of one shift before they become a {@link ReportDtos.DailyTotals}. */
    private static final class Acc {
        final ReportDtos.DailyTotals totals = new ReportDtos.DailyTotals();
        final Map<String, ReportDtos.MethodAmount> received = new LinkedHashMap<>();
        final Map<String, ReportDtos.MethodAmount> refunds = new LinkedHashMap<>();
        final Map<String, ReportDtos.MethodAmount> repayments = new LinkedHashMap<>();
    }

    private static Acc acc(Map<Long, Acc> map, Long shiftId) {
        return map.computeIfAbsent(shiftId, k -> new Acc());
    }

    private static void addMethod(Map<String, ReportDtos.MethodAmount> into, Object[] row) {
        ReportDtos.MethodAmount m = new ReportDtos.MethodAmount();
        m.setMethod(String.valueOf(row[1]));
        m.setTotal(dec(row[2]));
        m.setCount(num(row[3]));
        into.merge(m.getMethod(), m, DailyFinancialReportService::mergeMethod);
    }

    /**
     * Rows -> the DailyTotals of one shift. For a real shift the CASH row's amount is the ledger figure (SALE_CASH,
     * REFUND_CASH, CASH_REPAYMENT - net of change; its count stays the number of cash payment rows) exactly as the X
     * Report does. A shift-less bucket has no ledger (cash_events.shift_id is NOT NULL), so its cash rows are used as stored.
     */
    private ReportDtos.DailyTotals finish(Acc acc, boolean useLedger, String methodFilter) {
        ReportDtos.DailyTotals t = acc.totals;
        ReportDtos.DailyCashMovement m = t.getCashMovement();

        ReportDtos.DailyPayments p = t.getPayments();
        p.setByMethod(methods(acc.received, m.getSaleCash(), useLedger));
        ReportDtos.DailyRefunds r = t.getRefunds();
        r.setByMethod(methods(acc.refunds, m.getCashRefunds(), useLedger));
        ReportDtos.DailyRepayments rp = t.getRepayments();
        rp.setByMethod(methods(acc.repayments, m.getCashRepayments(), useLedger));

        if (methodFilter != null) {
            p.getByMethod().removeIf(x -> !normalizeMethod(x.getMethod()).equals(methodFilter));
            r.getByMethod().removeIf(x -> !normalizeMethod(x.getMethod()).equals(methodFilter));
            rp.getByMethod().removeIf(x -> !normalizeMethod(x.getMethod()).equals(methodFilter));
        }
        splitCash(p.getByMethod(), amounts -> {
            p.setCash(amounts[0]);
            p.setNonCash(amounts[1]);
            p.setTotal(amounts[0].add(amounts[1]));
        });
        splitCash(r.getByMethod(), amounts -> {
            r.setCash(amounts[0]);
            r.setNonCash(amounts[1]);
            r.setTotal(amounts[0].add(amounts[1]));
        });
        splitCash(rp.getByMethod(), amounts -> {
            rp.setCash(amounts[0]);
            rp.setNonCash(amounts[1]);
            rp.setTotal(amounts[0].add(amounts[1]));
        });
        // The one cash formula (ShiftCashService): the signed ledger events, outflows already negative.
        m.setNetMovement(m.getSaleCash().add(m.getCashRepayments()).add(m.getCashRefunds())
                .add(m.getCashIn()).add(m.getPaidIn()).add(m.getCashOut()).add(m.getPaidOut()));
        return t;
    }

    private static List<ReportDtos.MethodAmount> methods(Map<String, ReportDtos.MethodAmount> rows, BigDecimal ledgerCash,
            boolean useLedger) {
        List<ReportDtos.MethodAmount> out = new ArrayList<>();
        boolean sawCash = false;
        for (ReportDtos.MethodAmount row : rows.values()) {
            ReportDtos.MethodAmount copy = new ReportDtos.MethodAmount();
            copy.setMethod(row.getMethod());
            copy.setCount(row.getCount());
            if ("CASH".equals(row.getMethod())) {
                sawCash = true;
                copy.setTotal(useLedger ? ledgerCash : row.getTotal());
            } else {
                copy.setTotal(row.getTotal());
            }
            out.add(copy);
        }
        if (useLedger && !sawCash && ledgerCash.signum() != 0) {
            ReportDtos.MethodAmount cash = new ReportDtos.MethodAmount();
            cash.setMethod("CASH");
            cash.setTotal(ledgerCash);
            out.add(cash);
        }
        out.sort(Comparator.comparing(ReportDtos.MethodAmount::getMethod));
        return out;
    }

    private static void splitCash(List<ReportDtos.MethodAmount> rows, java.util.function.Consumer<BigDecimal[]> sink) {
        BigDecimal cash = BigDecimal.ZERO;
        BigDecimal nonCash = BigDecimal.ZERO;
        for (ReportDtos.MethodAmount m : rows) {
            if ("CASH".equals(m.getMethod())) {
                cash = cash.add(m.getTotal());
            } else {
                nonCash = nonCash.add(m.getTotal());
            }
        }
        sink.accept(new BigDecimal[] {cash, nonCash});
    }

    /** Adds [b] into [a]; every figure is additive across shifts, registers and stores (no drawer balances are in here). */
    static void merge(ReportDtos.DailyTotals a, ReportDtos.DailyTotals b) {
        ReportDtos.DailySales as = a.getSales(), bs = b.getSales();
        as.setSalesCount(as.getSalesCount() + bs.getSalesCount());
        as.setSubtotal(as.getSubtotal().add(bs.getSubtotal()));
        as.setDiscounts(as.getDiscounts().add(bs.getDiscounts()));
        as.setCharges(as.getCharges().add(bs.getCharges()));
        as.setTax(as.getTax().add(bs.getTax()));
        as.setTotalSales(as.getTotalSales().add(bs.getTotalSales()));
        as.setSalesBeforeTax(as.getSalesBeforeTax().add(bs.getSalesBeforeTax()));
        as.setCreditSalesCount(as.getCreditSalesCount() + bs.getCreditSalesCount());
        as.setCreditSales(as.getCreditSales().add(bs.getCreditSales()));
        as.setLateCompletionCount(as.getLateCompletionCount() + bs.getLateCompletionCount());
        as.setLateCompletionTotal(as.getLateCompletionTotal().add(bs.getLateCompletionTotal()));
        as.setCompletedAfterShiftClose(as.isCompletedAfterShiftClose() || bs.isCompletedAfterShiftClose());

        a.getPayments().setCash(a.getPayments().getCash().add(b.getPayments().getCash()));
        a.getPayments().setNonCash(a.getPayments().getNonCash().add(b.getPayments().getNonCash()));
        a.getPayments().setTotal(a.getPayments().getTotal().add(b.getPayments().getTotal()));
        a.getPayments().setByMethod(mergeMethods(a.getPayments().getByMethod(), b.getPayments().getByMethod()));

        a.getRefunds().setCash(a.getRefunds().getCash().add(b.getRefunds().getCash()));
        a.getRefunds().setNonCash(a.getRefunds().getNonCash().add(b.getRefunds().getNonCash()));
        a.getRefunds().setTotal(a.getRefunds().getTotal().add(b.getRefunds().getTotal()));
        a.getRefunds().setByMethod(mergeMethods(a.getRefunds().getByMethod(), b.getRefunds().getByMethod()));

        a.getRepayments().setCash(a.getRepayments().getCash().add(b.getRepayments().getCash()));
        a.getRepayments().setNonCash(a.getRepayments().getNonCash().add(b.getRepayments().getNonCash()));
        a.getRepayments().setTotal(a.getRepayments().getTotal().add(b.getRepayments().getTotal()));
        a.getRepayments().setByMethod(mergeMethods(a.getRepayments().getByMethod(), b.getRepayments().getByMethod()));

        ReportDtos.DailyCreditReturns ac = a.getCreditReturns(), bc = b.getCreditReturns();
        ac.setCount(ac.getCount() + bc.getCount());
        ac.setReturnedAmount(ac.getReturnedAmount().add(bc.getReturnedAmount()));
        ac.setReturnedTax(ac.getReturnedTax().add(bc.getReturnedTax()));
        ac.setCashRefunded(ac.getCashRefunded().add(bc.getCashRefunded()));
        ac.setBySource(mergeSources(ac.getBySource(), bc.getBySource()));

        ReportDtos.DailyCashMovement am = a.getCashMovement(), bm = b.getCashMovement();
        am.setSaleCash(am.getSaleCash().add(bm.getSaleCash()));
        am.setCashRepayments(am.getCashRepayments().add(bm.getCashRepayments()));
        am.setCashRefunds(am.getCashRefunds().add(bm.getCashRefunds()));
        am.setCashIn(am.getCashIn().add(bm.getCashIn()));
        am.setPaidIn(am.getPaidIn().add(bm.getPaidIn()));
        am.setCashOut(am.getCashOut().add(bm.getCashOut()));
        am.setPaidOut(am.getPaidOut().add(bm.getPaidOut()));
        am.setNetMovement(am.getNetMovement().add(bm.getNetMovement()));
    }

    private static List<ReportDtos.MethodAmount> mergeMethods(List<ReportDtos.MethodAmount> a, List<ReportDtos.MethodAmount> b) {
        Map<String, ReportDtos.MethodAmount> merged = new TreeMap<>();
        for (List<ReportDtos.MethodAmount> list : List.of(a, b)) {
            for (ReportDtos.MethodAmount m : list) {
                merged.merge(m.getMethod(), copy(m), DailyFinancialReportService::mergeMethod);
            }
        }
        return new ArrayList<>(merged.values());
    }

    private static ReportDtos.MethodAmount copy(ReportDtos.MethodAmount m) {
        ReportDtos.MethodAmount c = new ReportDtos.MethodAmount();
        c.setMethod(m.getMethod());
        c.setTotal(m.getTotal());
        c.setCount(m.getCount());
        return c;
    }

    private static ReportDtos.MethodAmount mergeMethod(ReportDtos.MethodAmount a, ReportDtos.MethodAmount b) {
        a.setTotal(a.getTotal().add(b.getTotal()));
        a.setCount(a.getCount() + b.getCount());
        return a;
    }

    // ── shift rows, reconciliation, snapshots ────────────────────────────────────────────────────────────────────

    /** One scalar row of {@link ShiftRepository#dailyShiftRows}. */
    private static final class ShiftRow {
        final Long id;
        final String status;
        final Long openedById;
        final String openedBy;
        final Instant openedAt;
        final Instant closedAt;
        final Instant approvedAt;
        final BigDecimal openingCash;
        final BigDecimal closingCash;
        final BigDecimal expectedCash;
        final BigDecimal variance;
        final Long registerId;
        final String registerCode;
        final String registerName;
        final Long registerStoreId;
        final String registerStoreName;
        final Long shiftStoreId;
        final String shiftStoreName;
        final String pendingSnapshot;
        final List<String> reasons = new ArrayList<>();

        ShiftRow(Object[] r) {
            id = ((Number) r[0]).longValue();
            status = (String) r[1];
            openedById = r[2] == null ? null : ((Number) r[2]).longValue();
            openedBy = (String) r[3];
            openedAt = (Instant) r[4];
            closedAt = (Instant) r[5];
            approvedAt = (Instant) r[6];
            openingCash = r[7] == null ? null : dec(r[7]);
            closingCash = r[8] == null ? null : dec(r[8]);
            expectedCash = r[9] == null ? null : dec(r[9]);
            variance = r[10] == null ? null : dec(r[10]);
            registerId = r[11] == null ? null : ((Number) r[11]).longValue();
            registerCode = (String) r[12];
            registerName = (String) r[13];
            registerStoreId = r[14] == null ? null : ((Number) r[14]).longValue();
            registerStoreName = (String) r[15];
            shiftStoreId = r[16] == null ? null : ((Number) r[16]).longValue();
            shiftStoreName = (String) r[17];
            pendingSnapshot = (String) r[18];
        }

        /** Shift -> Register -> Store; a shift without a register falls back to its own store; neither = no store. */
        Long storeId() {
            return registerStoreId != null ? registerStoreId : shiftStoreId;
        }

        String storeName() {
            return registerStoreId != null ? registerStoreName : shiftStoreName;
        }
    }

    /** The reconciliation figures a Z Report / pending snapshot carries (its {@code shift} section). */
    private static final class Snapshot {
        BigDecimal openingCash;
        BigDecimal closingCash;
        BigDecimal expectedCash;
        BigDecimal variance;
        Instant countedAt;
        String reportNumber;
    }

    private Snapshot parseSnapshot(String json, String reportNumber) {
        Snapshot s = new Snapshot();
        s.reportNumber = reportNumber;
        if (json == null || json.isBlank()) {
            return s;
        }
        try {
            JsonNode shift = objectMapper.readTree(json).path("shift");
            s.openingCash = decimal(shift.get("openingCash"));
            s.closingCash = decimal(shift.get("closingCash"));
            s.expectedCash = decimal(shift.get("expectedCash"));
            s.variance = decimal(shift.get("variance"));
            JsonNode counted = shift.get("countedAt");
            if (counted != null && !counted.isNull()) {
                s.countedAt = Instant.parse(counted.asText());
            }
        } catch (Exception e) {
            // an unreadable snapshot never breaks the report: the shift falls back to its stored values
        }
        return s;
    }

    private static BigDecimal decimal(JsonNode n) {
        return n == null || n.isNull() ? null : n.decimalValue();
    }

    /**
     * The shift's own stored facts plus its day slice. The reconciliation block is the shift's, from its own lifecycle
     * state: LIVE (open), PENDING_SNAPSHOT (counted, waiting), Z_FINAL (finalized), STORED_SHIFT (closed before Z Reports).
     */
    private ReportDtos.DailyShift shiftRow(ShiftRow c, ReportDtos.DailyTotals totals, Snapshot snap, BigDecimal liveExpected,
            Instant start, Instant end) {
        ReportDtos.DailyShift row = new ReportDtos.DailyShift();
        row.setShiftId(c.id);
        row.setStatus(c.status);
        row.setOpenedById(c.openedById);
        row.setOpenedBy(c.openedBy);
        row.setOpenedAt(c.openedAt);
        row.setClosedAt(c.closedAt);
        row.setAppearsBecause(new ArrayList<>(c.reasons));
        boolean openedBefore = c.openedAt != null && c.openedAt.isBefore(start);
        boolean runsPast = c.closedAt != null ? !c.closedAt.isBefore(end) : !Instant.now().isBefore(end);
        row.setSpansDates(openedBefore || runsPast);
        row.setDateSlice(row.isSpansDates());

        ReportDtos.DailyReconciliation rec = new ReportDtos.DailyReconciliation();
        rec.setOpeningCash(c.openingCash);
        switch (c.status) {
            case "OPEN" -> {
                rec.setSource("LIVE");
                rec.setExpectedCash(liveExpected);
            }
            case "PENDING_APPROVAL" -> {
                rec.setSource("PENDING_SNAPSHOT");
                fill(rec, c, snap);
            }
            default -> {
                if (snap != null && snap.reportNumber != null) {
                    rec.setSource("Z_FINAL");
                    rec.setZReportNumber(snap.reportNumber);
                    fill(rec, c, snap);
                } else {
                    rec.setSource("STORED_SHIFT");
                    rec.setCountedCash(c.closingCash);
                    rec.setExpectedCash(c.expectedCash);
                    rec.setVariance(c.variance);
                }
            }
        }
        row.setReconciliation(rec);
        row.setTotals(totals);
        return row;
    }

    /** Snapshot figures win; whatever the snapshot lacks comes from the values stored on the shift at the count. */
    private static void fill(ReportDtos.DailyReconciliation rec, ShiftRow c, Snapshot snap) {
        rec.setOpeningCash(snap != null && snap.openingCash != null ? snap.openingCash : c.openingCash);
        rec.setCountedCash(snap != null && snap.closingCash != null ? snap.closingCash : c.closingCash);
        rec.setExpectedCash(snap != null && snap.expectedCash != null ? snap.expectedCash : c.expectedCash);
        rec.setVariance(snap != null && snap.variance != null ? snap.variance : c.variance);
        rec.setCountedAt(snap != null ? snap.countedAt : null);
    }

    private static ReportDtos.DailyStore newStore(ShiftRow c) {
        ReportDtos.DailyStore st = new ReportDtos.DailyStore();
        st.setStoreId(c.storeId());
        st.setStoreName(c.storeName());
        st.setTotals(new ReportDtos.DailyTotals());
        return st;
    }

    private static ReportDtos.DailyRegister newRegister(ShiftRow c) {
        ReportDtos.DailyRegister dr = new ReportDtos.DailyRegister();
        dr.setRegisterId(c.registerId);
        dr.setCode(c.registerCode);
        dr.setName(c.registerName);
        dr.setTotals(new ReportDtos.DailyTotals());
        return dr;
    }

    private static ReportDtos.ShiftSummary summary(ReportDtos.DailyShift s, ReportDtos.DailyStore store,
            ReportDtos.DailyRegister register) {
        ReportDtos.ShiftSummary x = new ReportDtos.ShiftSummary();
        x.setShiftId(s.getShiftId());
        x.setOpenedBy(s.getOpenedBy());
        x.setOpenedAt(s.getOpenedAt());
        x.setClosedAt(s.getClosedAt());
        ReportDtos.DailyReconciliation rec = s.getReconciliation();
        x.setOpeningCash(rec.getOpeningCash());
        x.setClosingCash(rec.getCountedCash());
        x.setExpectedCash(rec.getExpectedCash());
        x.setVariance(rec.getVariance());
        x.setStatus(s.getStatus());
        x.setSalesTotal(s.getTotals().getSales().getTotalSales());
        x.setSalesCount(s.getTotals().getSales().getSalesCount());
        if (store != null) {
            x.setStoreId(store.getStoreId());
            x.setStoreName(store.getStoreName());
        }
        if (register != null) {
            x.setRegisterId(register.getRegisterId());
            x.setRegisterCode(register.getCode());
            x.setRegisterName(register.getName());
        }
        return x;
    }

    private static boolean in(Instant t, Instant start, Instant end) {
        return t != null && !t.isBefore(start) && t.isBefore(end);
    }

    private static Long id(Object o) {
        return o == null ? null : ((Number) o).longValue();
    }

    private static long num(Object o) {
        return o == null ? 0L : ((Number) o).longValue();
    }

    private static BigDecimal dec(Object o) {
        if (o == null) {
            return BigDecimal.ZERO;
        }
        return o instanceof BigDecimal b ? b : new BigDecimal(o.toString());
    }
}
