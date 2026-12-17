package com.kaknnea.pos.service;

import com.kaknnea.pos.domain.Shift;
import com.kaknnea.pos.repository.CashEventRepository;
import org.springframework.stereotype.Service;

import java.math.BigDecimal;
import java.util.List;

/**
 * The ONE expected-cash calculation, read from the signed cash_events ledger.
 *
 * <pre>
 *   Expected = Opening + SALE_CASH + CASH_REPAYMENT + REFUND_CASH(-) + CASH_IN + PAID_IN + CASH_OUT(-) + PAID_OUT(-)
 * </pre>
 * Outflows are stored negative, so the formula is a plain sum. Shift close, shift summary (and later X/Z
 * reports) must call this rather than recompute.
 */
@Service
public class ShiftCashService {

    public static final List<String> MANUAL_TYPES = List.of("CASH_IN", "CASH_OUT", "PAID_IN", "PAID_OUT");

    /** Every ledger type that changes the physical drawer. OPEN_SHIFT/CLOSE_SHIFT/OPEN_DRAWER do not. */
    public static final List<String> DRAWER_TYPES =
            List.of("SALE_CASH", "CASH_REPAYMENT", "REFUND_CASH", "CASH_IN", "CASH_OUT", "PAID_IN", "PAID_OUT");

    private final CashEventRepository cashEventRepository;

    public ShiftCashService(CashEventRepository cashEventRepository) {
        this.cashEventRepository = cashEventRepository;
    }

    public record Breakdown(BigDecimal openingCash, BigDecimal cashSales, BigDecimal cashRepayments,
            BigDecimal cashRefunds, BigDecimal manualCashEvents, BigDecimal expectedCash) {}

    /** The four manual drawer events separately (signed: outflows negative). Part of {@link Breakdown#manualCashEvents()}. */
    public record ManualEvents(BigDecimal cashIn, BigDecimal paidIn, BigDecimal cashOut, BigDecimal paidOut) {}

    public ManualEvents manualEvents(Shift shift) {
        return new ManualEvents(sum(shift, List.of("CASH_IN")), sum(shift, List.of("PAID_IN")),
                sum(shift, List.of("CASH_OUT")), sum(shift, List.of("PAID_OUT")));
    }

    public Breakdown breakdown(Shift shift) {
        BigDecimal opening = zero(shift.getOpeningCash());
        BigDecimal sales = sum(shift, List.of("SALE_CASH"));
        BigDecimal repayments = sum(shift, List.of("CASH_REPAYMENT"));
        BigDecimal refunds = sum(shift, List.of("REFUND_CASH"));
        BigDecimal manual = sum(shift, MANUAL_TYPES);
        BigDecimal expected = opening.add(sales).add(repayments).add(refunds).add(manual);
        return new Breakdown(opening, sales, repayments, refunds, manual, expected);
    }

    /**
     * Expected cash of many shifts in ONE query, by the same formula as {@link #breakdown}: opening cash plus every
     * drawer-moving ledger event of the shift. [openingByShiftId] maps each shift id to its opening cash.
     */
    public java.util.Map<Long, BigDecimal> expectedCashByShift(java.util.Map<Long, BigDecimal> openingByShiftId) {
        java.util.Map<Long, BigDecimal> expected = new java.util.HashMap<>();
        openingByShiftId.forEach((id, opening) -> expected.put(id, zero(opening)));
        if (openingByShiftId.isEmpty()) {
            return expected;
        }
        for (Object[] row : cashEventRepository.sumByShiftsAndTypes(openingByShiftId.keySet(), DRAWER_TYPES)) {
            Long id = ((Number) row[0]).longValue();
            expected.merge(id, zero((BigDecimal) row[1]), BigDecimal::add);
        }
        return expected;
    }

    public BigDecimal expectedCash(Shift shift) {
        return breakdown(shift).expectedCash();
    }

    private BigDecimal sum(Shift shift, List<String> types) {
        return zero(cashEventRepository.sumByShiftIdAndTypes(shift.getId(), types));
    }

    private static BigDecimal zero(BigDecimal v) {
        return v == null ? BigDecimal.ZERO : v;
    }
}
