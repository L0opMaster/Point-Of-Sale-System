package com.kaknnea.pos.dto;

import jakarta.validation.Valid;
import jakarta.validation.constraints.NotEmpty;
import jakarta.validation.constraints.NotNull;
import java.math.BigDecimal;
import java.util.List;
import lombok.Data;

public class HeldTicketDtos {
    @Data
    public static class UpsertRequest {
        private Long id;
        private String code;
        private String status;
        private String tableName;

        /**
         * How this order is served — DINE_IN, TAKEAWAY or DELIVERY — stored on the
         * ticket's Sale row (see {@link com.kaknnea.pos.domain.Sale#getOrderMode()}).
         * Sent on every hold so a ticket held without a table still knows it was
         * (e.g.) a takeaway, and can print that on its bill and receipt instead of
         * leaving the order-type row blank. Blank/null leaves an existing value
         * untouched, so an older client that doesn't send it can't wipe it.
         */
        private String orderMode;
        private Long storeId;
        private String terminalId;
        private Long shiftId;
        private Long cashierId;
        private Long customerId;
        private String displayName;
        private String comment;
        private Long assignedEmployeeId;
        private Long predefinedTicketId;
        private Integer version;

        /** Cart-level discount, already resolved to an absolute amount — see {@link com.kaknnea.pos.domain.Sale#getInvoiceDiscount()}. */
        private BigDecimal invoiceDiscount;

        /** Human-readable label for {@link #invoiceDiscount} — e.g. a named catalog Discount's nameEn. Null for a manually-typed amount. See SaleService#persistInvoiceDiscount. */
        private String discountReason;

        /**
         * Manager approval tokens (POST /api/approvals) for this save: a discount above the store's limit that this save
         * raises (action DISCOUNT_OVER_LIMIT, bound to the ticket's total discount), or taking every line off a ticket that was
         * already sent to the kitchen or paid on (action VOID_SALE).
         */
        private List<String> approvalTokens;

        @Valid
        private List<LineRequest> items;

        // Backward-compatible alias for older POS clients.
        @Valid
        private List<LineRequest> cart;
    }

    /** DELETE / POST void of a held ticket: why, and the manager's approval when the ticket needs one. */
    @Data
    public static class VoidRequest {
        private String reason;
        /** One-time token (action VOID_SALE, this ticket, its total) - needed for a ticket sent to the kitchen or paid on, unless the caller holds VOID_SALE. */
        private String approvalToken;
    }

    @Data
    public static class LineRequest {
        private Long lineId;
        @NotNull
        private BigDecimal qty;
        private BigDecimal unitPrice;
        /** This line's discount as a TOTAL for the line (all units). */
        private BigDecimal discount;
        /**
         * The same discount PER UNIT, under the name the apps' cart item uses ({@code CartItem.discountAmount}). Older apps sent
         * only this one and the server used to ignore it, so a held ticket lost its line discounts. When both arrive, {@link #discount}
         * wins.
         */
        private BigDecimal discountAmount;
        private String note;

        // Which QR self-order submission this line came from, if any — see
        // SaleLine.roundId. Round-tripped through this DTO so re-holding a
        // ticket after a POS edit doesn't lose the line's round grouping.
        private String roundId;

        @Valid
        @NotNull
        private ProductPayload product;

        // Modifier options chosen for this line (e.g. Sugar Level: 50%) — same
        // shape the POS cart sends at checkout (CartItem.selectedModifiers).
        @Valid
        private List<SelectedModifierPayload> selectedModifiers;
    }

    @Data
    public static class SelectedModifierPayload {
        private Long groupId;
        private String groupName;
        private Long optionId;
        private String optionName;
        private BigDecimal priceDelta;
    }

    @Data
    public static class ProductPayload {
        @NotNull
        private Long id;
        private String sku;
        private String barcode;
        private String nameEn;
        private String nameKm;
        private BigDecimal price;
    }

    @Data
    public static class HeldTicketResponse {
        private Long id;
        private String code;
        private String status;
        private BigDecimal total;
        /** The ticket's own priced breakdown — {@code subtotal - invoiceDiscount + taxAmount = total}. Clients show these rather than re-deriving tax from products. */
        private BigDecimal subtotal;
        private BigDecimal taxAmount;
        /** Cart-level discount, already resolved to an absolute amount — see {@link com.kaknnea.pos.domain.Sale#getInvoiceDiscount()}. */
        private BigDecimal invoiceDiscount;
        /** Human-readable label for {@link #invoiceDiscount} — read back from the sale's SaleDiscount audit row. Null for a manually-typed amount. */
        private String discountReason;
        private String createdAt;
        private String updatedAt;
        private List<LineResponse> items;
        private List<LineResponse> cart;
        private String tableName;
        private Long storeId;
        private String terminalId;
        private Long shiftId;
        private Long cashierId;
        private Long customerId;
        private String lockedBy;
        private String lockExpiresAt;
        private Long version;
        private String displayName;
        private String comment;
        private Long assignedEmployeeId;
        private Long predefinedTicketId;
        private String closedReason;

        /** True when deleting this ticket needs VOID_SALE or a manager's approval and a reason: it was sent to the kitchen or has a payment. */
        private boolean voidNeedsApproval;

        /** How this order is served — DINE_IN, TAKEAWAY or DELIVERY. See {@link UpsertRequest#orderMode}. */
        private String orderMode;

        /** "POS" (staff-entered), "CUSTOMER" (QR self-order), or "WAITER" — see Sale.orderSource. */
        private String orderSource;

        /**
         * Staff review of a customer/waiter-submitted order — SUBMITTED,
         * ACCEPTED, REJECTED, or null for a sale never submitted through
         * that flow. Orthogonal to {@link #status} (a rejected ticket stays
         * whatever status it already had, e.g. HOLD — see
         * Sale.acceptanceStatus's doc comment), so the POS UI needs this
         * field to tell a rejected held ticket apart from a normal one.
         */
        private String acceptanceStatus;

        /** When {@link #acceptanceStatus} is REJECTED, when that happened; null otherwise. */
        private String rejectedAt;
    }

    @Data
    public static class LineResponse {
        private String id;
        private Integer qty;
        /** The line's discount as a total for the line. */
        private Double discount;
        /** The same discount per unit ({@code discount / qty}): the name and meaning the apps' cart item reads back. */
        private Double discountAmount;
        private Double unitPrice;
        private String note;
        private Long addedAt;
        private String roundId;
        private ProductResponse product;
        private List<SelectedModifierPayload> selectedModifiers;
    }

    @Data
    public static class ProductResponse {
        private Long id;
        private String sku;
        private String barcode;
        private String nameEn;
        private String nameKm;
        private Double price;
        /**
         * This line's frozen tax — what it was actually priced with, not the
         * product's current setting: the rate applied (0 when the Global Tax
         * switch or the item's own switch was off), and the item's own switch
         * at that moment. {@code effectiveTaxRate} repeats the applied rate
         * under the name the product catalog uses, so a client reads one field
         * for both.
         */
        private Double taxRate;
        private Boolean taxEnabled;
        private Double effectiveTaxRate;
    }

    @Data
    public static class SplitRequest {
        private String idempotencyKey;

        @Valid
        @NotEmpty
        private List<SplitTargetRequest> targets;
    }

    @Data
    public static class SplitTargetRequest {
        private String newTicketName;
        private Long predefinedTicketId;

        @Valid
        @NotEmpty
        private List<SplitLineRequest> items;
    }

    @Data
    public static class SplitLineRequest {
        @NotNull
        private Long lineId;

        @NotNull
        private BigDecimal qty;
    }

    @Data
    public static class SplitResponse {
        private HeldTicketResponse originalTicket;
        private List<HeldTicketResponse> createdTickets;
        private Long operationId;
    }

    @Data
    public static class MergeRequest {
        private String idempotencyKey;

        @NotEmpty
        private List<Long> sourceTicketIds;

        @NotNull
        private Long targetTicketId;
    }

    @Data
    public static class MergeResponse {
        private HeldTicketResponse targetTicket;
        private List<Long> mergedSourceIds;
        private Long operationId;
    }

    @Data
    public static class MoveRequest {
        @NotNull
        private Long targetPredefinedTicketId;
    }

    @Data
    public static class MoveResponse {
        private HeldTicketResponse ticket;
        private Long operationId;
    }

    @Data
    public static class AssignRequest {
        private Long assignedEmployeeId;
    }

    @Data
    public static class AssignResponse {
        private HeldTicketResponse ticket;
        private Long operationId;
    }

    @Data
    public static class ReleaseRequest {
        /** Optional free-text reason, e.g. "Staff device disconnected" — recorded on the audit entry. */
        private String reason;
    }

    @Data
    public static class PredefinedTicketRequest {
        @NotNull
        private Long storeId;

        private String terminalId;

        @NotNull
        private String name;

        @NotNull
        private Integer sortOrder;

        private Boolean active;
    }

    @Data
    public static class PredefinedTicketResponse {
        private Long id;
        private Long storeId;
        private String terminalId;
        private String name;
        private Integer sortOrder;
        private Boolean active;
    }

    @Data
    public static class OccupancyResponse {
        private Long predefinedTicketId;
        private String name;
        private boolean occupied;
        private Long ticketId;
        private String ticketCode;
    }
}
