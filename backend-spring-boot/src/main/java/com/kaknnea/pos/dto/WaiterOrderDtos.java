package com.kaknnea.pos.dto;

import jakarta.validation.Valid;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotEmpty;
import jakarta.validation.constraints.NotNull;
import java.math.BigDecimal;
import java.util.List;
import lombok.Data;

/**
 * DTOs for the staff-facing waiter-ordering API ({@code
 * /api/pos/waiter-orders}) — an authenticated counterpart to {@link
 * QrPublicDtos}'s unauthenticated customer QR flow. Reuses {@link
 * QrPublicDtos.OrderItemRequest}/{@link QrPublicDtos.ModifierSelectionRequest}
 * for the item/modifier shape (identical validation rules — a waiter's
 * device sends the same kind of "productId + quantity + modifier
 * selections" the customer's QR menu does), since duplicating those would
 * only risk the two diverging.
 */
public class WaiterOrderDtos {
    @Data
    public static class WaiterOrderSubmitRequest {
        @NotNull
        private Long tableId;

        /** Idempotency key for this submission — same convention as QrPublicDtos.QrOrderSubmitRequest.roundId. */
        @NotBlank
        private String roundId;

        private String note;

        @Valid
        @NotEmpty
        private List<QrPublicDtos.OrderItemRequest> items;
    }

    @Data
    public static class WaiterOrderResponse {
        private Long saleId;
        private String saleNumber;
        private Long tableId;
        private String tableNumber;
        /**
         * The table's stable session-level ticket number (e.g.
         * "TK-2026-00007") — the same value for every order placed for this
         * table while its dining session stays open, unlike {@link
         * #saleNumber} which is unique per order. See
         * {@code DocumentNumberUtil#ticketNumber}.
         */
        private String ticketNumber;
        /** Always "WAITER" — see Sale.orderSource. */
        private String orderSource;
        /** Always "SUBMITTED" on a fresh submission — see Sale.acceptanceStatus. */
        private String acceptanceStatus;
        private int itemCount;
        private BigDecimal grandTotal;
        private String currency;
    }
}
