package com.kaknnea.pos.repository;

import com.kaknnea.pos.domain.DeviceEnrollmentCode;
import java.time.Instant;
import java.util.Optional;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

public interface DeviceEnrollmentCodeRepository extends JpaRepository<DeviceEnrollmentCode, Long> {
    Optional<DeviceEnrollmentCode> findByCodeHash(String codeHash);

    /**
     * Redeems a code: marks it used by {@code terminalId} only if it is still unused and unexpired. Returns 1 for the one caller that won
     * (two devices racing for the same code: the other gets 0).
     */
    @Modifying(clearAutomatically = true, flushAutomatically = true)
    @Query("update DeviceEnrollmentCode c set c.usedAt = :now, c.usedTerminalId = :terminalId "
            + "where c.id = :id and c.usedAt is null and c.expiresAt > :now")
    int redeem(@Param("id") Long id, @Param("terminalId") String terminalId, @Param("now") Instant now);

    /** Housekeeping: codes that can no longer be used. */
    @Modifying
    @Query("delete from DeviceEnrollmentCode c where c.expiresAt < :before")
    int deleteExpiredBefore(@Param("before") Instant before);
}
