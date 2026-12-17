package com.kaknnea.pos.security;

import java.time.Instant;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Optional;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.dao.EmptyResultDataAccessException;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.core.GrantedAuthority;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.stereotype.Service;

/**
 * Where a request's roles and permissions come from. Two different freshness rules, on purpose:
 * <ul>
 *   <li>"Is this user still allowed in at all?" (active flag and token version) is read from the database on EVERY request,
 *       so disabling a user, or changing/resetting their password, rejects their existing tokens on the next request.</li>
 *   <li>The roles and permissions themselves are cached for {@code app.security.authority-cache-seconds} (default 60) per
 *       user, so a role edit reaches users within a minute without a database read of the whole role graph per request.
 *       The role-assignment and role-edit endpoints clear the cache at once.</li>
 * </ul>
 * The OWNER role holds every permission (structural bypass); no other role does.
 */
@Service
public class AuthorityService {

    public record AuthState(long userId, boolean active, int tokenVersion) {}

    public record Snapshot(List<String> roles, Set<String> permissions) {}

    private record Cached(Snapshot snapshot, Instant expiresAt) {}

    private final JdbcTemplate jdbc;
    private final long ttlSeconds;
    private final ConcurrentHashMap<String, Cached> cache = new ConcurrentHashMap<>();
    private volatile Cached allPermissions;
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    @org.springframework.context.annotation.Lazy
    private com.kaknnea.pos.service.FeatureModuleService featureModuleService;

    public AuthorityService(JdbcTemplate jdbc, @Value("${app.security.authority-cache-seconds:60}") long ttlSeconds) {
        this.jdbc = jdbc;
        this.ttlSeconds = ttlSeconds;
    }

    public Optional<AuthState> authState(String email) {
        try {
            return Optional.ofNullable(jdbc.queryForObject("select id, active, token_version from users where email = ?",
                    (rs, i) -> new AuthState(rs.getLong(1), rs.getBoolean(2), rs.getInt(3)), email));
        } catch (EmptyResultDataAccessException e) {
            return Optional.empty();
        }
    }

    public Snapshot snapshot(String email) {
        Cached c = cache.get(email);
        if (c != null && c.expiresAt.isAfter(Instant.now())) {
            return c.snapshot;
        }
        List<String> roles = jdbc.queryForList("select r.name from users u join user_roles ur on ur.user_id = u.id "
                + "join roles r on r.id = ur.role_id where u.email = ? order by r.name", String.class, email);
        Set<String> perms = new LinkedHashSet<>(jdbc.queryForList("select distinct p.name from users u join user_roles ur on ur.user_id = u.id "
                + "join role_permissions rp on rp.role_id = ur.role_id join permissions p on p.id = rp.permission_id where u.email = ? order by p.name",
                String.class, email));
        // permissions granted to this one user on top of the role (user_permissions, V185)
        perms.addAll(jdbc.queryForList("select distinct p.name from users u join user_permissions up on up.user_id = u.id "
                + "join permissions p on p.id = up.permission_id where u.email = ?", String.class, email));
        boolean isSuperAdmin = roles.contains(RoleConstants.SUPER_ADMIN);
        if (isSuperAdmin) {
            perms.addAll(allPermissionNames());
        } else {
            if (roles.contains(RoleConstants.OWNER)) {
                perms.addAll(ownerPermissionNames());
            }
            if (featureModuleService != null) {
                if (roles.contains(RoleConstants.OWNER) || roles.contains(RoleConstants.SYSTEM_ADMIN)) {
                    perms.addAll(featureModuleService.selfServicePermissions());
                }
                perms.removeIf(p -> !featureModuleService.isPermissionAllowed(p));
                // Strip vendor-only infrastructure permissions unless explicitly unlocked by self-service toggles
                Set<String> unlocked = featureModuleService.selfServicePermissions();
                perms.removeIf(p -> InfrastructurePermissions.contains(p) && !unlocked.contains(p));
            }
        }
        Snapshot s = new Snapshot(roles, perms);
        cache.put(email, new Cached(s, Instant.now().plusSeconds(ttlSeconds)));
        return s;
    }

    public Set<String> allPermissionNames() {
        Cached c = allPermissions;
        if (c != null && c.expiresAt.isAfter(Instant.now())) {
            return c.snapshot.permissions;
        }
        Set<String> all = new LinkedHashSet<>(jdbc.queryForList("select name from permissions order by name", String.class));
        allPermissions = new Cached(new Snapshot(List.of(), all), Instant.now().plusSeconds(ttlSeconds));
        return all;
    }

    /** What the OWNER role holds structurally: every allowed permission except the infrastructure ones. */
    public Set<String> ownerPermissionNames() {
        Set<String> owner = new LinkedHashSet<>(allPermissionNames());
        owner.removeIf(InfrastructurePermissions::contains);
        if (featureModuleService != null) {
            owner.removeIf(p -> !featureModuleService.isPermissionAllowed(p));
        }
        return owner;
    }

    public void invalidate(String email) {
        cache.remove(email);
    }

    public void invalidateAll() {
        cache.clear();
        allPermissions = null;
    }

    public static GrantedAuthority role(String name) {
        return new SimpleGrantedAuthority(name.startsWith("ROLE_") ? name : "ROLE_" + name);
    }

    public static GrantedAuthority permission(String name) {
        return new SimpleGrantedAuthority(name.startsWith("PERM_") ? name : "PERM_" + name);
    }
}
