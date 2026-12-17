package com.kaknnea.pos.util;

import static org.junit.jupiter.api.Assertions.assertEquals;

import java.time.Instant;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.ZoneId;
import java.util.TimeZone;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

/** A shop day ends at midnight in Phnom Penh (UTC+7), not at UTC midnight. */
class BusinessTimeTest {

    private TimeZone original;

    @BeforeEach
    void serverRunsInUtc() {
        original = TimeZone.getDefault();
        TimeZone.setDefault(TimeZone.getTimeZone("UTC"));
    }

    @AfterEach
    void restoreZone() {
        TimeZone.setDefault(original);
    }

    @Test
    void anInstantAt2330InPhnomPenhBelongsToThatDayNotTheNextUtcDay() {
        // 2026-10-01 23:30 Phnom Penh == 2026-10-01 16:30Z
        assertEquals(LocalDate.parse("2026-10-01"), BusinessTime.dateOf(Instant.parse("2026-10-01T16:30:00Z")));
    }

    @Test
    void thePhnomPenhMidnightBoundaryIsExact() {
        assertEquals(LocalDate.parse("2026-10-01"), BusinessTime.dateOf(Instant.parse("2026-10-01T16:59:59Z"))); // 23:59:59
        assertEquals(LocalDate.parse("2026-10-02"), BusinessTime.dateOf(Instant.parse("2026-10-01T17:00:00Z"))); // 00:00:00
        assertEquals(LocalDate.parse("2026-10-02"), BusinessTime.dateOf(Instant.parse("2026-10-01T17:30:00Z"))); // 00:30
    }

    @Test
    void aStoredTimestampIsBucketedByItsPhnomPenhDay() {
        assertEquals(LocalDate.parse("2026-10-01"), BusinessTime.dateOf(LocalDateTime.parse("2026-10-01T16:59:00"))); // 23:59
        assertEquals(LocalDate.parse("2026-10-02"), BusinessTime.dateOf(LocalDateTime.parse("2026-10-01T17:00:00"))); // 00:00
        assertEquals(LocalDate.parse("2026-10-02"), BusinessTime.dateOf(LocalDateTime.parse("2026-10-01T17:30:00"))); // 00:30
    }

    @Test
    void aStoredTimestampIsReadInTheZoneTheServerWroteItIn() {
        // a server running in Phnom Penh writes wall-clock Phnom Penh time: 23:30 is still October 1
        TimeZone.setDefault(TimeZone.getTimeZone("Asia/Phnom_Penh"));
        assertEquals(LocalDate.parse("2026-10-01"), BusinessTime.dateOf(LocalDateTime.parse("2026-10-01T23:30:00")));
        assertEquals(LocalDate.parse("2026-10-02"), BusinessTime.dateOf(LocalDateTime.parse("2026-10-02T00:30:00")));
    }

    @Test
    void aDateRangeCoversTheWholePhnomPenhDays() {
        assertEquals(Instant.parse("2026-09-30T17:00:00Z"), BusinessTime.startOfDay(LocalDate.parse("2026-10-01")));
        assertEquals(Instant.parse("2026-10-01T17:00:00Z"), BusinessTime.endExclusive(LocalDate.parse("2026-10-01")));
        assertEquals(LocalDateTime.parse("2026-09-30T17:00:00"), BusinessTime.startOfDayStored(LocalDate.parse("2026-10-01")));
        assertEquals(LocalDateTime.parse("2026-10-01T17:00:00"), BusinessTime.endExclusiveStored(LocalDate.parse("2026-10-01")));
    }

    @Test
    void todayIsThePhnomPenhDate() {
        assertEquals(LocalDate.now(ZoneId.of("Asia/Phnom_Penh")), BusinessTime.today());
    }
}
