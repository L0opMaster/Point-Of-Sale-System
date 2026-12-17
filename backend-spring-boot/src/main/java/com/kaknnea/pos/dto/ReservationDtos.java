package com.kaknnea.pos.dto;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Positive;
import lombok.Data;

public class ReservationDtos {
    @Data
    public static class CreateRequest {
        @NotNull
        private Long tableId;

        private Long customerId; // optional link to an existing Customer record

        @NotBlank
        private String customerName;

        @NotBlank
        private String customerPhone;

        /** ISO-8601 date, e.g. "2026-08-25". */
        @NotBlank
        private String reservationDate;

        /** 24-hour "HH:mm", e.g. "19:00". */
        @NotBlank
        private String reservationTime;

        @NotNull
        @Positive
        private Integer guestCount;
        private String notes;
        /** Optional: the reservation's store; when its table has one, it must be that store (the table's store is used when left out). */
        private Long storeId;
    }

    @Data
    public static class ReservationResponse {
        private Long id;
        private Long tableId;
        private String tableNumber;
        private String tableDisplayName;
        private Long storeId;
        private String storeName;
        private Long customerId;
        private String customerName;
        private String customerPhone;
        private String reservationDate;
        private String reservationTime;
        private Integer guestCount;
        private String status;
        private String notes;
        private String createdByName;
        private String createdAt;
        private String confirmedAt;
        private String arrivedAt;
        private String seatedAt;
        private String completedAt;
        private String cancelledAt;
        private String noShowAt;

        /**
         * reservationDate + reservationTime + the business's configured
         * grace period, as an ISO instant — the table is held until this
         * moment. Computed server-side so Flutter never has to do its own
         * business-rule date math (only display formatting).
         */
        private String graceExpiresAt;

        /** True once `graceExpiresAt` has passed while status is still CONFIRMED. */
        private boolean late;
    }
}
