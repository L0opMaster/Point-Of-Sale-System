package com.kaknnea.pos.service;

import com.kaknnea.pos.domain.Payment;
import com.kaknnea.pos.domain.Shift;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.dto.XReportDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.PaymentRepository;
import com.kaknnea.pos.repository.SaleRepository;
import com.kaknnea.pos.repository.ShiftRepository;
import com.kaknnea.pos.repository.UserRepository;
import com.kaknnea.pos.util.SecurityUtil;
import org.springframework.security.access.AccessDeniedException;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.math.BigDecimal;
import java.time.Instant;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.List;
import java.util.Set;

/**
 * The X Report: a read-only snapshot of one shift. Everything here is a read - no event, payment, sale or shift is
 * created or changed, so it is safe to request repeatedly.
 *
 * <p>Ownership of each section (see {@link XReportDtos}):
 * <ul>
 *   <li>Sales (gross / discount / tax / net) - {@code Sale.shift}, the shift where the order was created;</li>
 *   <li>Payments, refunds, repayments - {@code Payment.shift}, the shift that RECEIVED the money; never Sale.shift;</li>
 *   <li>Cash drawer - {@code CashEvent.shift} via {@link ShiftCashService}, the one expected-cash calculation.</li>
 * </ul>
 * Cash received is taken from the ledger's SALE_CASH because a cash payment row stores what the customer HANDED OVER
 * (change is not kept per row), whereas the ledger stores what stayed in the drawer. Non-cash methods never give
 * change, so their payment rows are exact.
 */
@Service
public class XReportService {

    /** Sale statuses that count as sales activity of a shift. VOID and unpaid/draft states are not sales. */
    static final Set<String> SALE_STATUSES = Set.of("PAID", "CREDIT", "REFUNDED", "PARTIALLY_REFUNDED");

    private final ShiftRepository shiftRepository;
    private final UserRepository userRepository;
    private final SaleRepository saleRepository;
    private final PaymentRepository paymentRepository;
    private final ShiftCashService shiftCashService;
    private final ShiftService shiftService;

    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private StoreScopeGuard storeScope;

    public XReportService(ShiftRepository shiftRepository, UserRepository userRepository, SaleRepository saleRepository,
            PaymentRepository paymentRepository, ShiftCashService shiftCashService, ShiftService shiftService) {
        this.shiftRepository = shiftRepository;
        this.userRepository = userRepository;
        this.saleRepository = saleRepository;
        this.paymentRepository = paymentRepository;
        this.shiftCashService = shiftCashService;
        this.shiftService = shiftService;
    }

    /** The shift of the calling device / register (the same resolution as /api/shifts/active). */
    @Transactional(readOnly = true)
    public XReportDtos.XReportResponse current() {
        User actor = userRepository.findByEmail(SecurityUtil.currentUsername()).orElseThrow();
        Shift shift = shiftService.findActiveShift(actor);
        if (shift == null) {
            throw new ApiException("No active shift on this register");
        }
        return build(shift);
    }

    /**
     * A named shift - current or historical. Knowing an id is not enough: the shift's own cashier, or someone who
     * may force-close any shift or read every shift's reports (SHIFTS_REPORTS_VIEW_ALL), may read it.
     *
     * @param registerId optional: when given, the shift must be on that register
     */
    @Transactional(readOnly = true)
    public XReportDtos.XReportResponse forShift(Long shiftId, Long registerId) {
        User actor = userRepository.findByEmail(SecurityUtil.currentUsername()).orElseThrow();
        // A device bound to one register that names another register in the header is refused, as everywhere else.
        ShiftResolver.effectiveRegisterId();
        Shift shift = shiftRepository.findById(shiftId).orElseThrow(() -> new ApiException("Shift not found"));
        boolean own = shift.getOpenedBy() != null && shift.getOpenedBy().getId().equals(actor.getId());
        if (!own && !ShiftResolver.mayViewAnyShiftReport()) {
            throw new AccessDeniedException("Not allowed to view this shift's report");
        }
        if (!own && storeScope != null) {
            Long sid = ZReportService.storeIdOf(shift);
            if (sid != null) {
                storeScope.authorize(sid, "X Report of shift " + shiftId);
            }
        }
        if (registerId != null && (shift.getRegister() == null || !registerId.equals(shift.getRegister().getId()))) {
            throw new ApiException("This shift does not belong to the requested register");
        }
        return build(shift);
    }

    /**
     * The X Report's figures for {@code shift}, for the Z Report to freeze at finalization. The same calculation as
     * the live X Report - nothing new is calculated for Z. Joins the finalizing transaction (it must not be read-only).
     */
    @Transactional(propagation = org.springframework.transaction.annotation.Propagation.MANDATORY)
    public XReportDtos.XReportResponse snapshotFigures(Shift shift) {
        return build(shift);
    }

    private XReportDtos.XReportResponse build(Shift shift) {
        Long id = shift.getId();
        ShiftCashService.Breakdown cash = shiftCashService.breakdown(shift);
        ShiftCashService.ManualEvents manual = shiftCashService.manualEvents(shift);

        XReportDtos.XReportResponse r = new XReportDtos.XReportResponse();
        r.setGeneratedAt(Instant.now());
        r.setActiveShift(!"CLOSED".equals(shift.getStatus()));
        r.setShift(shiftInfo(shift));
        r.setSales(sales(id));

        // Received: positive, non-repayment payment rows of THIS (receiving) shift. Cash comes from the ledger.
        List<XReportDtos.MethodTotal> received = methods(paymentRepository.xReportReceivedByMethod(id,
                List.of(Payment.PaymentStatus.COMPLETED, Payment.PaymentStatus.REFUNDED)), cash.cashSales());
        XReportDtos.PaymentsSection payments = new XReportDtos.PaymentsSection();
        payments.setByMethod(received);
        payments.setCash(cash.cashSales());
        payments.setNonCash(nonCash(received));
        payments.setTotal(cash.cashSales().add(payments.getNonCash()));
        r.setPayments(payments);

        List<XReportDtos.MethodTotal> refundRows = methods(
                paymentRepository.xReportRefundsByMethod(id, Payment.PaymentStatus.REFUNDED), cash.cashRefunds());
        XReportDtos.RefundsSection refunds = new XReportDtos.RefundsSection();
        refunds.setByMethod(refundRows);
        refunds.setCashRefunds(cash.cashRefunds());
        refunds.setNonCashRefunds(nonCash(refundRows));
        refunds.setTotalRefunds(cash.cashRefunds().add(refunds.getNonCashRefunds()));
        r.setRefunds(refunds);

        List<XReportDtos.MethodTotal> repaymentRows = methods(
                paymentRepository.xReportRepaymentsByMethod(id, Payment.PaymentStatus.COMPLETED), cash.cashRepayments());
        XReportDtos.RepaymentsSection repayments = new XReportDtos.RepaymentsSection();
        repayments.setByMethod(repaymentRows);
        repayments.setCashRepayments(cash.cashRepayments());
        repayments.setNonCashRepayments(nonCash(repaymentRows));
        repayments.setTotalRepayments(cash.cashRepayments().add(repayments.getNonCashRepayments()));
        r.setRepayments(repayments);

        XReportDtos.CashDrawerSection drawer = new XReportDtos.CashDrawerSection();
        drawer.setOpeningCash(cash.openingCash());
        drawer.setCashSales(cash.cashSales());
        drawer.setCashRepayments(cash.cashRepayments());
        drawer.setCashRefunds(cash.cashRefunds());
        drawer.setCashIn(manual.cashIn());
        drawer.setPaidIn(manual.paidIn());
        drawer.setCashOut(manual.cashOut());
        drawer.setPaidOut(manual.paidOut());
        drawer.setExpectedCash(cash.expectedCash());
        drawer.setClosingCash(shift.getClosingCash());
        drawer.setVariance(shift.getVariance());
        r.setCashDrawer(drawer);
        return r;
    }

    private XReportDtos.ShiftInfo shiftInfo(Shift shift) {
        XReportDtos.ShiftInfo i = new XReportDtos.ShiftInfo();
        i.setShiftId(shift.getId());
        i.setStatus(shift.getStatus());
        if (shift.getStore() != null) {
            i.setStoreId(shift.getStore().getId());
            i.setStoreName(shift.getStore().getName());
        }
        if (shift.getRegister() != null) {
            i.setRegisterId(shift.getRegister().getId());
            i.setRegisterCode(shift.getRegister().getCode());
            i.setRegisterName(shift.getRegister().getName());
        }
        if (shift.getOpenedBy() != null) {
            i.setOpenedById(shift.getOpenedBy().getId());
            i.setOpenedBy(shift.getOpenedBy().getFullName());
        }
        i.setOpenedAt(shift.getOpenedAt());
        i.setClosedBy(shift.getClosedBy() != null ? shift.getClosedBy().getFullName() : null);
        i.setClosedAt(shift.getClosedAt());
        return i;
    }

    /** Sales activity from the frozen sale values; nothing is recalculated from today's tax / price settings. */
    private XReportDtos.SalesSection sales(Long shiftId) {
        XReportDtos.SalesSection s = new XReportDtos.SalesSection();
        for (Object[] row : saleRepository.xReportSalesByStatus(shiftId, SALE_STATUSES)) {
            String status = (String) row[0];
            long count = ((Number) row[1]).longValue();
            s.setSalesCount(s.getSalesCount() + count);
            s.setGrossSales(s.getGrossSales().add(dec(row[2])));
            s.setDiscounts(s.getDiscounts().add(dec(row[3])));
            s.setTax(s.getTax().add(dec(row[4])));
            s.setNetSales(s.getNetSales().add(dec(row[5])));
            s.setCreditReturns(s.getCreditReturns().add(dec(row[6])));
            if ("CREDIT".equals(status)) {
                s.setCreditSalesCount(s.getCreditSalesCount() + count);
                s.setCreditSales(s.getCreditSales().add(dec(row[5])));
            }
            if ("REFUNDED".equals(status) || "PARTIALLY_REFUNDED".equals(status)) {
                s.setRefundedSalesCount(s.getRefundedSalesCount() + count);
            }
        }
        return s;
    }

    /**
     * Rows -> per-method totals. The CASH row's amount is replaced by the ledger figure (net of change; refunds and
     * repayments are the same numbers either way) while its count stays the number of cash payment rows; a ledger
     * cash figure with no cash row still shows (count 0).
     */
    private List<XReportDtos.MethodTotal> methods(List<Object[]> rows, BigDecimal ledgerCash) {
        List<XReportDtos.MethodTotal> out = new ArrayList<>();
        boolean sawCash = false;
        for (Object[] row : rows) {
            XReportDtos.MethodTotal m = new XReportDtos.MethodTotal();
            m.setMethod(String.valueOf(row[0]));
            m.setCount(((Number) row[2]).longValue());
            if ("CASH".equals(m.getMethod())) {
                sawCash = true;
                m.setTotal(ledgerCash);
            } else {
                m.setTotal(dec(row[1]));
            }
            out.add(m);
        }
        if (!sawCash && ledgerCash.signum() != 0) {
            XReportDtos.MethodTotal m = new XReportDtos.MethodTotal();
            m.setMethod("CASH");
            m.setTotal(ledgerCash);
            out.add(m);
        }
        out.sort(Comparator.comparing(XReportDtos.MethodTotal::getMethod));
        return out;
    }

    private static BigDecimal nonCash(List<XReportDtos.MethodTotal> rows) {
        return rows.stream().filter(m -> !"CASH".equals(m.getMethod())).map(XReportDtos.MethodTotal::getTotal)
                .reduce(BigDecimal.ZERO, BigDecimal::add);
    }

    private static BigDecimal dec(Object value) {
        return value == null ? BigDecimal.ZERO : ((BigDecimal) value);
    }
}
