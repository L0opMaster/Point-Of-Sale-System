package com.kaknnea.pos.util;

import java.time.Instant;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.ZoneId;

/**
 * The shop's business day. Every report that buckets a timestamp into a date, or
 * turns a date range into an instant range, goes through here so that "2026-10-06"
 * means the same 24 hours in the sales, purchasing and cost reports (a shop in
 * Phnom Penh closes its day at local midnight, not at UTC midnight).
 */
public final class BusinessTime {

    public static final ZoneId ZONE = ZoneId.of("Asia/Phnom_Penh");

    private BusinessTime() {}

    /** First instant of {@code day} in the business zone. */
    public static Instant startOfDay(LocalDate day) {
        return day.atStartOfDay(ZONE).toInstant();
    }

    /** First instant AFTER {@code day} (exclusive upper bound of a date range ending on {@code day}). */
    public static Instant endExclusive(LocalDate day) {
        return day.plusDays(1).atStartOfDay(ZONE).toInstant();
    }

    /** The business date an instant falls on. */
    public static LocalDate dateOf(Instant instant) {
        return instant.atZone(ZONE).toLocalDate();
    }

    /**
     * The business date of a stored {@code LocalDateTime} timestamp (e.g. {@code Payment.createdAt}).
     * Hibernate writes those columns as wall-clock time in the server's own zone (UTC on the deployed
     * server), so read them back in that same zone, then convert to the business zone: a payment at
     * 2026-10-01 16:30 UTC is 23:30 in Phnom Penh and belongs to October 1, not October 2.
     */
    public static LocalDate dateOf(LocalDateTime stored) {
        return dateOf(stored.atZone(ZoneId.systemDefault()).toInstant());
    }

    /** {@link #startOfDay} as the {@code LocalDateTime} that stored-timestamp columns are queried with. */
    public static LocalDateTime startOfDayStored(LocalDate day) {
        return LocalDateTime.ofInstant(startOfDay(day), ZoneId.systemDefault());
    }

    /** {@link #endExclusive} as a {@code LocalDateTime} for querying stored-timestamp columns. */
    public static LocalDateTime endExclusiveStored(LocalDate day) {
        return LocalDateTime.ofInstant(endExclusive(day), ZoneId.systemDefault());
    }

    public static LocalDate today() {
        return LocalDate.now(ZONE);
    }
}
