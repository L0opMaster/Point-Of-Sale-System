package com.kaknnea.pos.service;

import java.util.List;

/**
 * The Dining &amp; Tickets rules that are decided in code (not in a {@code @PreAuthorize}): the NEW granular permission first, then the legacy
 * one(s) it replaces. A caller qualifies with ANY name in a list, so a role or a per-user grant that only holds a legacy permission keeps working.
 * Names are stored without the {@code PERM_} prefix. The controllers' guards list the same names (annotations need literals).
 */
public final class DiningPermissions {
    private DiningPermissions() {}

    /** Placing a ticket, table or reservation that has no store yet into a store (the "Needs a store" page). OWNER may always. */
    public static final List<String> ASSIGN_STORE = List.of("DINING_TABLES_ASSIGN_STORE");
    /** Deleting (voiding) a held ticket that was sent to the kitchen or paid on without a manager; the same right approves another's. */
    public static final List<String> TICKET_VOID = List.of("DINING_TICKETS_VOID", "VOID_SALE", "POS_RECEIPTS_VOID");
}
