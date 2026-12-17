package com.kaknnea.pos.dto;

import jakarta.validation.constraints.NotNull;
import java.util.List;
import lombok.Data;

/** The "Needs a store" list: open tickets, tables and reservations nobody has placed in a store yet. */
public class NeedsStoreDtos {

    @Data
    public static class NeedsStoreResponse {
        /** After this many hours an open ticket with no store is highlighted ({@code overdue}); it is never auto-voided. */
        private int alertHours;
        private List<TicketRow> tickets;
        private List<TableRow> tables;
        private List<ReservationRow> reservations;
        /** The stores a manager can place these in (id and name only). */
        private List<StoreRow> stores;
    }

    @Data
    public static class StoreRow {
        private Long id;
        private String name;
    }

    @Data
    public static class TicketRow {
        private Long id;
        private String status;
        private String displayName;
        private String tableNumber;
        private String createdAt;
        private long ageHours;
        private boolean overdue;
        private String createdBy;
    }

    @Data
    public static class TableRow {
        private Long id;
        private String tableNumber;
        private String displayName;
        private String section;
    }

    @Data
    public static class ReservationRow {
        private Long id;
        private String tableNumber;
        private String customerName;
        private String reservationDate;
        private String reservationTime;
        private String status;
    }

    @Data
    public static class AssignRequest {
        @NotNull
        private Long storeId;
    }
}
