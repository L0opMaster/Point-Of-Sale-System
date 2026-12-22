package com.kaknnea.pos.security;

import com.kaknnea.pos.util.RoleUtil;
import com.kaknnea.pos.util.SecurityUtil;
import java.util.Collection;
import java.util.Set;
import java.util.TreeSet;
import com.kaknnea.pos.exception.ActionForbiddenException;
import org.springframework.stereotype.Component;

/**
 * The subset rule of permission delegation: a caller may hand out only permissions they hold themselves. An OWNER or SYSTEM_ADMIN (a
 * "king") is exempt. Everything that gives, or takes away, a permission - a role assignment, a role edit, a per-user grant - goes
 * through {@link #requireMayGrant}, so the rule lives in one place. The infrastructure permissions are stricter: only a SYSTEM_ADMIN hands
 * them out, whoever else holds one, so the separation of IT from the business cannot be undone from the business side.
 */
@Component
public class PermissionDelegationGuard {
    public static final String MESSAGE = "You cannot grant permissions you do not possess";
    public static final String INFRASTRUCTURE_MESSAGE = "Only a super administrator can grant store, register and device permissions";

    private final AuthorityService authorityService;
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    @org.springframework.context.annotation.Lazy
    private com.kaknnea.pos.service.FeatureModuleService featureModuleService;

    public PermissionDelegationGuard(AuthorityService authorityService) {
        this.authorityService = authorityService;
    }

    public boolean callerIsKing() {
        return RoleUtil.hasRole(RoleConstants.SUPER_ADMIN) || RoleUtil.hasRole(RoleConstants.OWNER);
    }

    public boolean mayGrantInfrastructure() {
        return RoleUtil.hasRole(RoleConstants.SUPER_ADMIN);
    }

    public Set<String> unlockedInfrastructure() {
        return featureModuleService != null ? featureModuleService.selfServicePermissions() : Set.of();
    }

    public boolean mayGrantInfrastructurePermission(String permission) {
        if (mayGrantInfrastructure()) {
            return true;
        }
        return unlockedInfrastructure().contains(strip(permission));
    }

    public Set<String> lockedInfrastructurePermissions() {
        if (mayGrantInfrastructure()) {
            return Set.of();
        }
        Set<String> locked = new TreeSet<>(InfrastructurePermissions.ALL);
        locked.removeAll(unlockedInfrastructure());
        return locked;
    }

    /** What the caller may hand out: every allowed permission for SUPER_ADMIN/OWNER, otherwise exactly what they hold (names without PERM_). */
    public Set<String> grantable() {
        String me = SecurityUtil.currentUsername();
        Set<String> held = callerIsKing() ? authorityService.allPermissionNames()
                : me == null ? Set.of() : authorityService.snapshot(me).permissions();
        if (mayGrantInfrastructure()) {
            return held;
        }
        Set<String> grantable = new TreeSet<>(held);
        grantable.removeIf(p -> InfrastructurePermissions.contains(p) && !mayGrantInfrastructurePermission(p));
        if (featureModuleService != null) {
            grantable.removeIf(p -> !featureModuleService.isPermissionAllowed(p));
        }
        return grantable;
    }

    /** @throws ActionForbiddenException (403) when {@code requested} contains a permission the caller may not hand out. */
    public void requireMayGrant(Collection<String> requested) {
        if (requested == null || requested.isEmpty()) {
            return;
        }
        if (!mayGrantInfrastructure()) {
            if (requested.stream().anyMatch(p -> InfrastructurePermissions.contains(p) && !mayGrantInfrastructurePermission(p))) {
                throw new ActionForbiddenException(INFRASTRUCTURE_MESSAGE);
            }
            if (featureModuleService != null && requested.stream().anyMatch(p -> !featureModuleService.isPermissionAllowed(p))) {
                throw new ActionForbiddenException("Cannot grant permissions for a disabled feature module");
            }
        }
        if (!callerIsKing()) {
            requireSubset(grantable(), requested);
        }
    }

    /** The pure rule, for tests: every name in {@code requested} must be in {@code held}. */
    public static void requireSubset(Set<String> held, Collection<String> requested) {
        Set<String> heldNames = new TreeSet<>();
        held.forEach(p -> heldNames.add(strip(p)));
        for (String p : requested) {
            if (!heldNames.contains(strip(p))) {
                throw new ActionForbiddenException(MESSAGE);
            }
        }
    }

    private static String strip(String p) {
        return p.startsWith("PERM_") ? p.substring(5) : p;
    }
}
