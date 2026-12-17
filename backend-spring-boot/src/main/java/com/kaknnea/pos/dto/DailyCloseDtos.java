package com.kaknnea.pos.dto;

import java.math.BigDecimal;
import java.time.Instant;
import java.util.List;
import lombok.Data;

/**
 * The store daily close (decision 38): one store's day, made by adding up the Z Reports of all its shifts (all registers) finalized that
 * business day. It reads the stored Z snapshots, so it never disagrees with them. With no store (an all-stores caller) {@code byStore} holds
 * each store's close and the top-level figures are their total.
 */
public class DailyCloseDtos {

    @Data
    public static class ZLine {
        private Long shiftId;
        private String reportNumber;
        private String registerCode;
        private String registerName;
        private String openedBy;
        private Instant closedAt;
        private BigDecimal netSales = BigDecimal.ZERO;
    }

    @Data
    public static class Voids {
        private long count;
        private BigDecimal total = BigDecimal.ZERO;
    }

    @Data
    public static class DailyClose {
        private String date;
        private Long storeId;
        private String storeName;
        /** The header of the store (its own settings over the company's); null for the all-stores total. */
        private ZReportDtos.ZStoreHeader storeHeader;
        private int shiftCount;
        private List<ZLine> shiftReports = List.of();
        private XReportDtos.SalesSection sales = new XReportDtos.SalesSection();
        /** Discounts given (the sales section's discounts, repeated here for the print). */
        private BigDecimal discounts = BigDecimal.ZERO;
        private XReportDtos.PaymentsSection payments = new XReportDtos.PaymentsSection();
        private XReportDtos.RefundsSection refunds = new XReportDtos.RefundsSection();
        private XReportDtos.RepaymentsSection repayments = new XReportDtos.RepaymentsSection();
        /** Opening, expected, counted cash and variance, added up over the shifts. */
        private XReportDtos.CashDrawerSection cashDrawer = new XReportDtos.CashDrawerSection();
        private Voids voids = new Voids();
        /** Only in the all-stores view: each store's own close. */
        private List<DailyClose> byStore;
    }
}
