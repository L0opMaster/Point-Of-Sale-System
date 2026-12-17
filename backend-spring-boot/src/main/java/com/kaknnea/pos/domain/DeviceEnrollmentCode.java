package com.kaknnea.pos.domain;

import jakarta.persistence.*;
import lombok.Getter;
import lombok.Setter;

import java.time.Instant;

/**
 * A one-time code a manager issued to enroll a device (V203). Only its SHA-256 hash is kept; it is valid until {@code expiresAt} and for
 * one exchange ({@code usedAt}, {@code usedTerminalId} record which device redeemed it).
 */
@Entity
@Table(name = "device_enrollment_codes")
@Getter
@Setter
public class DeviceEnrollmentCode {
    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @Column(name = "code_hash", nullable = false, unique = true, length = 64)
    private String codeHash;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "issued_by_user_id")
    private User issuedBy;

    @Column(name = "created_at", nullable = false)
    private Instant createdAt;

    @Column(name = "expires_at", nullable = false)
    private Instant expiresAt;

    @Column(name = "used_at")
    private Instant usedAt;

    @Column(name = "used_terminal_id", length = 80)
    private String usedTerminalId;
}
