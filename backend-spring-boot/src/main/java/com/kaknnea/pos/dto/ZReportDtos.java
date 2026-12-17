package com.kaknnea.pos.dto;

import com.fasterxml.jackson.annotation.JsonIgnoreProperties;
import lombok.Data;

import java.math.BigDecimal;
import java.time.Instant;

/**
 * The Z Report: the FINAL financial snapshot of one shift, as stored when the shift was finalized. Every field here
 * is a stored value - names, currency, sales, payments, drawer - so it reads the same months later whatever happens
 * to the live data. The money sections reuse the X Report's section types and its sign convention (money leaving the
 * drawer is negative); the figures themselves are frozen copies.
 */
public class ZReportDtos {

    @Data
    @JsonIgnoreProperties(ignoreUnknown = true)
    public static class ZStoreHeader {
        private String businessName;
        private String address;
        private String phone;
        private String taxIdLine;
        private String footer;
    }

    @Data
    @JsonIgnoreProperties(ignoreUnknown = true)
    public static class ZReportSnapshot {
        private String reportNumber;
        private int schemaVersion;
        private Instant finalizedAt;
        /** Always true: a finalized Z Report is never edited. */
        private boolean readOnly = true;
        /** Currency code in force when the shift was finalized. */
        private String currency;
        /**
         * When the money/sales/open-item figures were taken: CASHIER_COUNT (frozen at the cashier's count, then
         * approved later), CLOSE (a direct close: count and close are one moment), or APPROVAL_FALLBACK (a shift
         * that was already pending before count snapshots existed: only approval-time figures are available).
         */
        private String figuresBasis;
        private ZShift shift;
        /** The header of the shift's store (its own settings over the company's), frozen at finalization; absent in older reports. */
        private ZStoreHeader storeHeader;
        private ZApproval approval;
        /** Present only when another cashier's shift was force-closed by a manager. */
        private ZForceClose forceClose;
        private ZOpenItems openItemsAtClose;
        private XReportDtos.SalesSection sales;
        private XReportDtos.PaymentsSection payments;
        private XReportDtos.RefundsSection refunds;
        private XReportDtos.RepaymentsSection repayments;
        private XReportDtos.CashDrawerSection cashDrawer;
        /** True when the drawer's ledger-derived expected cash equals the expected cash stored on the shift. */
        private boolean cashReconciled;
    }

    @Data
    @JsonIgnoreProperties(ignoreUnknown = true)
    public static class ZShift {
        private Long shiftId;
        private String status;
        private Long storeId;
        private String storeName;
        private Long registerId;
        private String registerCode;
        private String registerName;
        private Long openedById;
        private String openedBy;
        private Instant openedAt;
        /** When the cashier's count was taken and the figures were frozen. */
        private Instant countedAt;
        private Long closedById;
        private String closedBy;
        private Instant closedAt;
        private BigDecimal openingCash;
        private BigDecimal closingCash;
        private BigDecimal expectedCash;
        private BigDecimal variance;
    }

    @Data
    @JsonIgnoreProperties(ignoreUnknown = true)
    public static class ZApproval {
        /** How the shift was finalized: CASHIER_CLOSE, MANAGER_CLOSE, APPROVED_AFTER_PENDING or FORCE_CLOSE. */
        private String closePath;
        private BigDecimal varianceThreshold;
        /** True when the count's variance exceeded the threshold. */
        private boolean varianceOverThreshold;
        private Long approvedById;
        private String approvedBy;
        private Instant approvedAt;
        private String approvalNote;
    }

    @Data
    @JsonIgnoreProperties(ignoreUnknown = true)
    public static class ZForceClose {
        private Long forceClosedById;
        private String forceClosedBy;
        private Long authorisedById;
        private String authorisedBy;
        private String reason;
    }

    /** What was still open when the shift closed - activity that can later settle in another shift. */
    @Data
    @JsonIgnoreProperties(ignoreUnknown = true)
    public static class ZOpenItems {
        private long heldTickets;
        private long inProgressTickets;
        private BigDecimal outstandingCredit = BigDecimal.ZERO;
    }

    /** One entry of the Z Report list: a finalized shift the caller may open, with just enough to pick it. */
    @Data
    public static class ZReportListItem {
        private Long shiftId;
        private String reportNumber;
        private Instant finalizedAt;
        private String storeName;
        private String registerCode;
        private String registerName;
        private Long openedById;
        private String openedBy;
        private Instant openedAt;
        private Instant closedAt;
        private BigDecimal closingCash;
        private BigDecimal variance;
    }
}
