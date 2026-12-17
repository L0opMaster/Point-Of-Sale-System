package com.kaknnea.pos.dto;

import lombok.Data;

import java.time.Instant;
import java.util.Map;

public class AuditLogDtos {

    @Data
    public static class AuditLogResponse {
        private Long id;
        private String scope;
        private String sourceApp;
        private Long actorId;
        private String actorEmail;
        private String actorName;
        private String actorRole;
        private Long storeId;
        private String terminalId;
        private String ipAddress;
        private String httpMethod;
        private String requestPath;
        private Integer statusCode;
        private String action;
        private String entity;
        private String entityId;
        private String summary;
        private String beforeJson;
        private String afterJson;
        private Instant createdAt;
    }

    @Data
    public static class AuditSummaryResponse {
        private long totalLast24h;
        private long platformLast24h;
        private long clientLast24h;
        private Map<String, Long> bySourceApp;
        private Map<String, Long> byHttpMethod;
    }

    @Data
    public static class ClientAuditEventRequest {
        private String sourceApp;
        private String action;
        private String entity;
        private String entityId;
        private Long storeId;
        private String summary;
    }
}
