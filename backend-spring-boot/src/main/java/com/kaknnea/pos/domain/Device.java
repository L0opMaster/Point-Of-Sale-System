package com.kaknnea.pos.domain;

import jakarta.persistence.*;
import lombok.Getter;
import lombok.Setter;

import java.time.Instant;

@Entity
@Table(name = "devices")
@Getter
@Setter
public class Device {
    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @Column(name = "terminal_id", nullable = false, unique = true, length = 80)
    private String terminalId;

    @Column(length = 120)
    private String name;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "user_id")
    private User user;

    /** The register this device operates; NULL for legacy / unassigned devices (see V151). */
    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "register_id")
    private Register register;

    /**
     * The store of a device that holds no register (a waiter phone, a kitchen screen, a terminated device); NULL otherwise. While a register is
     * held, the register's store is the device's store and this stays NULL. See {@code DeviceService#effectiveStore}.
     */
    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "store_id")
    private Store store;

    @Column(name = "last_seen_at")
    private Instant lastSeenAt;

    @Column(nullable = false)
    private boolean active = true;

    /**
     * SHA-256 (hex) of the device secret this device received when it was enrolled (see {@code DeviceEnrollmentService}); NULL while it
     * was never enrolled. The secret itself is never stored: a sign-in with this terminal id must present it.
     */
    @Column(name = "secret_hash", length = 64)
    private String secretHash;

    @Column(name = "secret_issued_at")
    private Instant secretIssuedAt;

    /** True once the device holds a device secret: its terminal id alone no longer signs in. */
    public boolean isEnrolled() {
        return secretHash != null;
    }
}
