package com.kaknnea.pos.domain;

import jakarta.persistence.*;
import lombok.Getter;
import lombok.Setter;

import java.time.Instant;

@Entity
@Table(name = "audit_logs")
@Getter
@Setter
public class AuditLog {
    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "actor_id")
    private User actor;

    @Column(nullable = false, length = 50)
    private String action;

    @Column(nullable = false, length = 60)
    private String entity;

    @Column(name = "entity_id", length = 60)
    private String entityId;

    @Column(name = "before_json", columnDefinition = "json")
    private String beforeJson;

    @Column(name = "after_json", columnDefinition = "json")
    private String afterJson;

    /** PLATFORM (vendor/SUPER_ADMIN only) or CLIENT (organization activity). */
    @Column(nullable = false, length = 20)
    private String scope = "CLIENT";

    /** Originating app: ADMIN_WEB, POS_DESKTOP, MOBILE_POS, WAITER_APP, KITCHEN_DISPLAY, QR_MENU, BARCODE_SCANNER, CUSTOMER_SCREEN. */
    @Column(name = "source_app", length = 40)
    private String sourceApp;

    @Column(name = "actor_email", length = 150)
    private String actorEmail;

    @Column(name = "actor_role", length = 40)
    private String actorRole;

    @Column(name = "store_id")
    private Long storeId;

    @Column(name = "terminal_id", length = 80)
    private String terminalId;

    @Column(name = "ip_address", length = 64)
    private String ipAddress;

    @Column(name = "http_method", length = 10)
    private String httpMethod;

    @Column(name = "request_path", length = 255)
    private String requestPath;

    @Column(name = "status_code")
    private Integer statusCode;

    @Column(length = 500)
    private String summary;

    @Column(name = "created_at", nullable = false)
    private Instant createdAt = Instant.now();
}
