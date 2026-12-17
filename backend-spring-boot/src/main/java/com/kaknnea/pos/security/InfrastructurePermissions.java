package com.kaknnea.pos.security;

import java.util.Set;

/**
 * The IT infrastructure permissions: creating and editing stores and registers, enrolling and binding devices, terminating a device of any
 * store and reinstating one. By default only the SYSTEM_ADMIN role holds them (V207). DEVICE_TERMINATE is deliberately not one: terminating a
 * device of one's own store is the emergency stop for a stolen device, so OWNER and MANAGER hold it (V208). These are the one exception to "the OWNER role holds every permission", so the
 * OWNER's widening ({@link AuthorityService#ownerPermissionNames}) leaves them out; an owner who should have one gets it as a per-user permission
 * from a SYSTEM_ADMIN, the only caller who may hand these out ({@link PermissionDelegationGuard}).
 */
public final class InfrastructurePermissions {

    private InfrastructurePermissions() {}

    public static final Set<String> ALL = Set.of(
            "STORE_MANAGE",
            "SHIFTS_REGISTERS_MANAGE",
            "SHIFTS_REGISTERS_BIND_DEVICE",
            "DEVICE_TERMINATE_ALL");

    /** Is {@code permission} (with or without the PERM_ prefix) one of them? */
    public static boolean contains(String permission) {
        return permission != null && ALL.contains(permission.startsWith("PERM_") ? permission.substring(5) : permission);
    }
}
