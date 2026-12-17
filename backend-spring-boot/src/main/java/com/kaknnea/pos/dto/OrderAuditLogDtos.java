package com.kaknnea.pos.dto;

import java.time.Instant;
import lombok.Data;
import org.springframework.data.domain.Page;

public class OrderAuditLogDtos {
    @Data
    public static class OrderAuditLogEntry {
        private Long id;
        private Long saleId;
        private String saleNumber;
        private String ticketNumber;
        private String tableNumber;
        private String actorFullName;
        private String actorEmail;
        private String source;
        private Instant createdAt;
    }

    @Data
    public static class OrderAuditLogPageResponse {
        private Page<OrderAuditLogEntry> entries;
    }
}
