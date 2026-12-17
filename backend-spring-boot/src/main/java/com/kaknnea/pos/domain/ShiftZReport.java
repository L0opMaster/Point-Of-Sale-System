package com.kaknnea.pos.domain;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.FetchType;
import jakarta.persistence.GeneratedValue;
import jakarta.persistence.GenerationType;
import jakarta.persistence.Id;
import jakarta.persistence.JoinColumn;
import jakarta.persistence.OneToOne;
import jakarta.persistence.Table;
import lombok.AccessLevel;
import lombok.Getter;
import lombok.NoArgsConstructor;

import java.time.Instant;

/**
 * The final Z Report of one shift. Created once, when the shift becomes CLOSED, and never changed: every column is
 * non-updatable, there are no setters, and the repository offers no update or delete. The snapshot JSON is the
 * report exactly as it stood at finalization - nothing is recalculated from live tables when it is read.
 */
@Entity
@Table(name = "shift_z_reports")
@Getter
@NoArgsConstructor(access = AccessLevel.PROTECTED)
public class ShiftZReport {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @OneToOne(fetch = FetchType.LAZY, optional = false)
    @JoinColumn(name = "shift_id", nullable = false, updatable = false, unique = true)
    private Shift shift;

    @Column(name = "report_number", nullable = false, updatable = false, unique = true, length = 30)
    private String reportNumber;

    @Column(name = "schema_version", nullable = false, updatable = false)
    private int schemaVersion;

    @Column(name = "finalized_at", nullable = false, updatable = false)
    private Instant finalizedAt;

    @Column(name = "snapshot_json", nullable = false, updatable = false, columnDefinition = "LONGTEXT")
    private String snapshotJson;

    @Column(name = "created_at", insertable = false, updatable = false)
    private Instant createdAt;

    public ShiftZReport(Shift shift, String reportNumber, int schemaVersion, Instant finalizedAt, String snapshotJson) {
        this.shift = shift;
        this.reportNumber = reportNumber;
        this.schemaVersion = schemaVersion;
        this.finalizedAt = finalizedAt;
        this.snapshotJson = snapshotJson;
    }
}
