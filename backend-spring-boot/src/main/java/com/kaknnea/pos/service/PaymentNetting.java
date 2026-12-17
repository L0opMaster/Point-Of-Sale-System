package com.kaknnea.pos.service;

import com.kaknnea.pos.domain.Payment;
import com.kaknnea.pos.domain.Sale;
import com.kaknnea.pos.dto.ReportDtos;
import java.math.BigDecimal;
import java.util.ArrayList;
import java.util.Collection;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;

/**
 * What a sale's payments really brought in, for the "by payment method" totals.
 *
 * <p>A payment row stores what the customer HANDED OVER. Pay a 125,000 bill
 * with 1,000,000 cash and the row says 1,000,000 although 875,000 went straight
 * back as change. Adding those rows up made the payment-method totals bigger
 * than the sales (1,696,500 against 808,000 net sales). The sale's own
 * {@code paidAmount} is what it kept, so the cash rows are reduced by the
 * difference. (A refund adds a negative payment row AND lowers {@code paidAmount}
 * by the same amount, so a refund is never mistaken for change.)
 *
 * <p>Works from the payment rows and {@code paidAmount}, not the sale's
 * {@code changeAmount} field, which is empty on older sales.
 */
public final class PaymentNetting {

    private PaymentNetting() {}

    /**
     * The amount each payment kept, in the same order as [payments]. Change only
     * ever comes out of cash, so it is taken from the cash payments; anything
     * else is returned as it is.
     */
    public static List<BigDecimal> keptAmounts(List<Payment> payments, BigDecimal paidAmount) {
        List<BigDecimal> kept = new ArrayList<>();
        BigDecimal handedOver = BigDecimal.ZERO;
        for (Payment p : payments) {
            BigDecimal amount = nz(p.getAmount());
            kept.add(amount);
            handedOver = handedOver.add(amount);
        }
        if (paidAmount == null) {
            return kept;
        }
        BigDecimal change = handedOver.subtract(paidAmount);
        if (change.signum() <= 0) {
            return kept;
        }
        for (int i = 0; i < payments.size() && change.signum() > 0; i++) {
            if (!isCash(payments.get(i)) || kept.get(i).signum() <= 0) {
                continue;
            }
            BigDecimal take = kept.get(i).min(change);
            kept.set(i, kept.get(i).subtract(take));
            change = change.subtract(take);
        }
        return kept;
    }

    /** One row per payment method: what was kept, and how many payments. */
    public static List<ReportDtos.PaymentBreakdown> breakdown(Collection<Sale> sales) {
        Map<String, BigDecimal> totals = new LinkedHashMap<>();
        Map<String, Integer> counts = new LinkedHashMap<>();
        for (Sale sale : sales) {
            List<Payment> payments = paymentsOf(sale);
            List<BigDecimal> kept = keptAmounts(payments, sale.getPaidAmount());
            for (int i = 0; i < payments.size(); i++) {
                String method = payments.get(i).getMethod();
                totals.merge(method, kept.get(i), BigDecimal::add);
                counts.merge(method, 1, Integer::sum);
            }
        }
        List<ReportDtos.PaymentBreakdown> rows = new ArrayList<>();
        totals.forEach((method, total) -> {
            ReportDtos.PaymentBreakdown row = new ReportDtos.PaymentBreakdown();
            row.setMethod(method);
            row.setTotal(total);
            row.setCount(counts.get(method));
            rows.add(row);
        });
        return rows;
    }

    /** Method -> what was kept, for reports that want just the amounts. */
    public static Map<String, BigDecimal> methodTotals(Collection<Sale> sales) {
        Map<String, BigDecimal> totals = new LinkedHashMap<>();
        for (ReportDtos.PaymentBreakdown row : breakdown(sales)) {
            totals.put(row.getMethod(), row.getTotal());
        }
        return totals;
    }

    /** Cash actually kept (cash handed over minus the change given back). */
    public static BigDecimal cashKept(Collection<Sale> sales) {
        BigDecimal total = BigDecimal.ZERO;
        for (Sale sale : sales) {
            List<Payment> payments = paymentsOf(sale);
            List<BigDecimal> kept = keptAmounts(payments, sale.getPaidAmount());
            for (int i = 0; i < payments.size(); i++) {
                if (isCash(payments.get(i))) {
                    total = total.add(kept.get(i));
                }
            }
        }
        return total;
    }

    private static List<Payment> paymentsOf(Sale sale) {
        return sale.getPayments() == null ? List.of() : sale.getPayments();
    }

    private static boolean isCash(Payment payment) {
        return payment.getMethod() != null && "CASH".equals(payment.getMethod().toUpperCase(Locale.ROOT));
    }

    private static BigDecimal nz(BigDecimal v) {
        return v == null ? BigDecimal.ZERO : v;
    }
}
