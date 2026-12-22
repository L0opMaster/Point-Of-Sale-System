package com.kaknnea.pos.dto;

import lombok.Data;

import java.math.BigDecimal;
import java.util.List;

public class KitchenTicketDtos {

    @Data
    public static class KitchenTicketResponse {
        private Long id;
        private Long saleId;
        private String saleNumber;
        private Long tableId;
        private String tableNumber;
        /** Café waiting/queue label (from Sale.displayName when applicable). */
        private String waitingNumber;
        /** The branch this ticket belongs to (its order's store, else its table's, else its shift's); null when none is known. */
        private Long storeId;
        private String storeName;
        /** "POS", "CUSTOMER", or "WAITER" — see Sale.orderSource. */
        private String orderSource;
        private String createdAt;
        private String createdByName;
        /** WAITING, COOKING, FINISHED, CUSTOMER_RECEIVED, or CANCELLED. */
        private String status;
        private String cookingStartedAt;
        private String finishedAt;
        private String cancelledAt;
        /** Set once the waiter has delivered the food — see KitchenTicketService#markCustomerReceived. */
        private String customerReceivedAt;
        private List<KitchenTicketLineResponse> lines;
    }

    @Data
    public static class KitchenTicketLineResponse {
        private Long productId;
        private String productNameEn;
        private String productNameKm;
        private BigDecimal quantity;
        private String modifierSummary;
        private String note;
        private String roundId;
    }
}
