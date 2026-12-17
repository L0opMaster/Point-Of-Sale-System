package com.kaknnea.pos.security;

import java.util.Set;

/**
 * Safety-rule role names for the Vendor (SUPER_ADMIN) > Client Owner (OWNER) > Client Admin (SYSTEM_ADMIN) > Staff
 * hierarchy.
 *
 * <ul>
 *   <li>{@link #SUPER_ADMIN} — Vendor / System Maintainer (completely outside the client's 5 default roles).</li>
 *   <li>{@link #OWNER} — Client Business Owner (manages their business and client SYSTEM_ADMIN/staff).</li>
 *   <li>{@link #SYSTEM_ADMIN} — Client's own internal admin role (under OWNER).</li>
 * </ul>
 */
public final class RoleConstants {
    private RoleConstants() {}

    public static final String SUPER_ADMIN = "SUPER_ADMIN";
    public static final String OWNER = "OWNER";
    public static final String SYSTEM_ADMIN = "SYSTEM_ADMIN";

    /** Protected roles that cannot be created via custom-role endpoint or touched by branch staff. */
    public static final Set<String> PROTECTED_ROLES = Set.of(SUPER_ADMIN, OWNER, SYSTEM_ADMIN);

    /** Structural roles whose permission templates are permanently locked (never editable). */
    public static final Set<String> LOCKED_ROLES = Set.of(SUPER_ADMIN, OWNER);
}
