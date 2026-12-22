package com.kaknnea.pos.service;

import com.kaknnea.pos.domain.Role;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.dto.UserDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.RoleRepository;
import com.kaknnea.pos.repository.UserRepository;
import com.kaknnea.pos.security.AuthorityService;
import com.kaknnea.pos.security.RoleConstants;
import com.kaknnea.pos.util.RoleUtil;
import com.kaknnea.pos.util.SecurityUtil;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.access.AccessDeniedException;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.List;
import java.util.stream.Collectors;

@Service
public class UserService {
    private final UserRepository userRepository;
    private final RoleRepository roleRepository;
    private final PasswordEncoder passwordEncoder;

    public UserService(UserRepository userRepository, RoleRepository roleRepository, PasswordEncoder passwordEncoder) {
        this.userRepository = userRepository;
        this.roleRepository = roleRepository;
        this.passwordEncoder = passwordEncoder;
    }

    /**
     * A king (OWNER, SYSTEM_ADMIN, or a caller with every store) sees every user. A general sees only the users who share at least one
     * ACTIVE store membership with them, and never an OWNER or SYSTEM_ADMIN account.
     */
    @Transactional(readOnly = true)
    public List<UserDtos.UserResponse> list() {
        boolean superAdmin = RoleUtil.hasRole(RoleConstants.SUPER_ADMIN);
        List<User> users = userRepository.findAll();
        if (storeAccess.hasAllStoresAccess()) {
            return users.stream()
                    .filter(u -> superAdmin || !holds(u, RoleConstants.SUPER_ADMIN))
                    .map(this::toResponse)
                    .collect(Collectors.toList());
        }
        java.util.Set<Long> myStores = storeAccess.usableStoreIds();
        java.util.Set<Long> sharing = myStores.isEmpty()
                ? java.util.Set.of()
                : new java.util.HashSet<>(userStoreRepository.findActiveUserIdsByStoreIds(myStores));
        return users.stream()
                .filter(u -> sharing.contains(u.getId()))
                .filter(u -> PROTECTED_ROLES.stream().noneMatch(r -> holds(u, r)))
                .map(this::toResponse)
                .collect(Collectors.toList());
    }

    @Transactional(readOnly = true)
    public List<String> listAssignableRoleNames() {
        boolean superAdmin = RoleUtil.hasRole(RoleConstants.SUPER_ADMIN);
        boolean owner = RoleUtil.hasRole(RoleConstants.OWNER);
        return roleRepository.findAll().stream()
                .map(Role::getName)
                .filter(name -> superAdmin
                        || (owner && !RoleConstants.SUPER_ADMIN.equals(name))
                        || !PROTECTED_ROLES.contains(name))
                .sorted()
                .collect(Collectors.toList());
    }

    @Transactional
    public UserDtos.UserResponse create(UserDtos.UserCreateRequest request) {
        if (userRepository.findByEmail(request.getEmail()).isPresent()) {
            throw new ApiException("Email already exists");
        }
        boolean superAdmin = RoleUtil.hasRole(RoleConstants.SUPER_ADMIN);
        boolean owner = RoleUtil.hasRole(RoleConstants.OWNER);
        java.util.List<Role> resolvedRoles = new java.util.ArrayList<>();
        if (request.getRoles() != null) {
            for (String r : request.getRoles()) {
                Role role = roleRepository.findByName(r).orElseThrow(() -> new ApiException("Role not found: " + r));
                String canonical = role.getName().toUpperCase(java.util.Locale.ROOT);
                if (!superAdmin && RoleConstants.SUPER_ADMIN.equals(canonical)) {
                    throw new AccessDeniedException("Only a super administrator can create a SUPER_ADMIN account");
                }
                if (!(superAdmin || owner) && PROTECTED_ROLES.contains(canonical)) {
                    throw new AccessDeniedException("Only an owner or super administrator can create an owner or system administrator account");
                }
                requireRoleWithinCaller(role);
                resolvedRoles.add(role);
            }
        }
        // A general (not Top Management) hires into their own store(s): the account is bound to them below, so the manager keeps seeing it.
        // With no store of their own there is nothing to bind to, and an unbound account would be invisible to them - refuse.
        // An explicit storeId binds the account to that one store: a general may name only a store they can use (else 403), Top Management
        // any existing store. Without one: a general's account goes to every store of theirs, Top Management's stays unbound.
        boolean general = !storeAccess.hasAllStoresAccess();
        java.util.Set<Long> bindTo;
        if (request.getStoreId() != null) {
            if (general && !storeAccess.usableStoreIds().contains(request.getStoreId())) {
                throw new com.kaknnea.pos.exception.ActionForbiddenException("You can only add a user to one of your own stores");
            }
            if (jdbc.queryForObject("select count(*) from stores where id = ?", Integer.class, request.getStoreId()) == 0) {
                throw new ApiException("Store not found");
            }
            bindTo = java.util.Set.of(request.getStoreId());
        } else {
            bindTo = general ? storeAccess.usableStoreIds() : java.util.Set.of();
            if (general && bindTo.isEmpty()) {
                throw new ApiException("You are not assigned to a store, so you cannot create a user");
            }
        }
        User user = new User();
        user.setEmail(request.getEmail());
        user.setUsername(resolveNewUsername(request.getUsername(), request.getEmail()));
        user.setFullName(request.getFullName());
        user.setPasswordHash(passwordEncoder.encode(request.getPassword()));
        user.getRoles().addAll(resolvedRoles);
        User saved = userRepository.save(user);
        if (!bindTo.isEmpty()) {
            Long actor = jdbc.queryForList("select id from users where email = ?", Long.class, SecurityUtil.currentUsername()).stream().findFirst().orElse(null);
            for (Long storeId : new java.util.TreeSet<>(bindTo)) {
                jdbc.update("insert into user_stores (user_id, store_id, active, granted_by) values (?, ?, 1, ?)", saved.getId(), storeId, actor);
            }
        }
        for (Role r : saved.getRoles()) {
            roleAudit.log(r.getId(), r.getName(), saved.getId(), null, "ASSIGN_ROLE", "user created");
        }
        return toResponse(saved);
    }

    @Autowired private JdbcTemplate jdbc;
    @Autowired private com.kaknnea.pos.security.StoreAccessService storeAccess;
    @Autowired private com.kaknnea.pos.repository.UserStoreRepository userStoreRepository;
    @Autowired private AuthorityService authorityService;
    @Autowired private RoleAuditService roleAudit;
    /** Optional: tells the live WebSocket registry which sockets to end when an account is switched on or off. */
    @Autowired(required = false) private org.springframework.context.ApplicationEventPublisher events;

    @Autowired private com.kaknnea.pos.security.PermissionDelegationGuard delegationGuard;
    @Autowired private com.kaknnea.pos.repository.PermissionRepository permissionRepository;
    @Autowired(required = false) private com.kaknnea.pos.security.RateLimitFilter rateLimitFilter;

    private static final java.util.Set<String> PROTECTED_ROLES = RoleConstants.PROTECTED_ROLES;

    private boolean holds(User u, String role) {
        return u.getRoles().stream().anyMatch(r -> role.equals(r.getName()));
    }

    /** Active users holding a given role, not counting {@code exceptUserId}. */
    private int otherActiveRoleHolders(String roleName, Long exceptUserId) {
        return jdbc.queryForObject("select count(*) from users u join user_roles ur on ur.user_id = u.id join roles r on r.id = ur.role_id "
                + "where r.name = ? and u.active = 1 and u.id <> ?", Integer.class, roleName, exceptUserId);
    }

    /**
     * Vendor (SUPER_ADMIN) > Client Owner (OWNER) > Client Admin (SYSTEM_ADMIN) & Staff.
     * Nobody may change their own roles or status.
     */
    private void requireMayManage(User target) {
        String me = SecurityUtil.currentUsername();
        if (me != null && me.equalsIgnoreCase(target.getEmail())) {
            throw new AccessDeniedException("You cannot change your own roles or status");
        }
        boolean superAdmin = RoleUtil.hasRole(RoleConstants.SUPER_ADMIN);
        boolean owner = RoleUtil.hasRole(RoleConstants.OWNER);
        if (holds(target, RoleConstants.SUPER_ADMIN) && !superAdmin) {
            throw new AccessDeniedException("Only a super administrator can manage a SUPER_ADMIN account");
        }
        if (PROTECTED_ROLES.stream().anyMatch(r -> holds(target, r)) && !(superAdmin || owner)) {
            throw new AccessDeniedException("Only an owner or super administrator can change an owner or system administrator account");
        }
    }

    @Transactional
    public UserDtos.UserResponse setStatus(Long id, boolean active) {
        User user = userRepository.findById(id).orElseThrow(() -> new ApiException("User not found"));
        requireMayManage(user);
        requireSharesStore(user); // a branch manager switches accounts on and off only in their own store
        if (!active && user.isActive() && holds(user, RoleConstants.SUPER_ADMIN)
                && otherActiveRoleHolders(RoleConstants.SUPER_ADMIN, user.getId()) == 0) {
            throw new ApiException("The last active super administrator cannot be disabled");
        }
        if (!active && user.isActive() && holds(user, RoleConstants.OWNER)
                && otherActiveRoleHolders(RoleConstants.OWNER, user.getId()) == 0) {
            throw new ApiException("The last active owner cannot be disabled");
        }
        if (user.isActive() != active) {
            // disabling ends every session at once; re-enabling must not revive tokens issued before the disable
            user.setTokenVersion(user.getTokenVersion() + 1);
        }
        boolean changed = user.isActive() != active;
        user.setActive(active);
        UserDtos.UserResponse out = toResponse(userRepository.save(user));
        authorityService.invalidate(user.getEmail());
        if (changed) {
            // the user's live feeds end as soon as this commits, not at the next request
            com.kaknnea.pos.websocket.LiveSessionRevocationEvent.publish(events,
                    com.kaknnea.pos.websocket.LiveSessionRevocationEvent.forUserSessionsBefore(user.getId(), user.getTokenVersion(),
                            active ? "Account re-enabled, sign in again" : "Account disabled"));
        }
        return out;
    }

    /** Gives the user exactly one role (the database keeps the many-to-many table for compatibility). Audited. */
    @Transactional
    public UserDtos.UserResponse setRoles(Long id, UserDtos.UserRolesRequest request) {
        User user = userRepository.findById(id).orElseThrow(() -> new ApiException("User not found"));
        List<String> wanted = request.getRoles() == null ? List.of() : request.getRoles().stream().distinct().toList();
        if (wanted.size() != 1) {
            throw new ApiException("A user has exactly one role");
        }
        Role role = roleRepository.findByName(wanted.get(0)).orElseThrow(() -> new ApiException("Role not found: " + wanted.get(0)));
        requireMayManage(user);
        requireSharesStore(user);
        requireRoleWithinCaller(role);
        boolean superAdmin = RoleUtil.hasRole(RoleConstants.SUPER_ADMIN);
        boolean owner = RoleUtil.hasRole(RoleConstants.OWNER);
        if (RoleConstants.SUPER_ADMIN.equals(role.getName()) && !superAdmin) {
            throw new AccessDeniedException("Only a super administrator can give the SUPER_ADMIN role");
        }
        if (PROTECTED_ROLES.contains(role.getName()) && !(superAdmin || owner)) {
            throw new AccessDeniedException("Only an owner or super administrator can give the " + role.getName() + " role");
        }
        if (holds(user, RoleConstants.SUPER_ADMIN) && !RoleConstants.SUPER_ADMIN.equals(role.getName())
                && user.isActive() && otherActiveRoleHolders(RoleConstants.SUPER_ADMIN, user.getId()) == 0) {
            throw new ApiException("The last active super administrator cannot be demoted");
        }
        if (holds(user, RoleConstants.OWNER) && !RoleConstants.OWNER.equals(role.getName())
                && user.isActive() && otherActiveRoleHolders(RoleConstants.OWNER, user.getId()) == 0) {
            throw new ApiException("The last active owner cannot be demoted");
        }
        List<String> before = user.getRoles().stream().map(Role::getName).sorted().toList();
        user.getRoles().clear();
        user.getRoles().add(role);
        UserDtos.UserResponse out = toResponse(userRepository.save(user));
        for (String old : before) {
            if (!old.equals(role.getName())) {
                roleAudit.log(null, old, user.getId(), null, "REMOVE_ROLE", request.getReason());
            }
        }
        if (!before.contains(role.getName())) {
            roleAudit.log(role.getId(), role.getName(), user.getId(), null, "ASSIGN_ROLE", request.getReason());
        }
        authorityService.invalidate(user.getEmail());
        return out;
    }

    /**
     * Subset rule for a role assignment: a non-king may give a role only when every permission of it is one they hold. An OWNER appointing a
     * SYSTEM_ADMIN is the exception: it is the only way to get a new administrator, so a shop that loses its own is never locked out.
     */
    private void requireRoleWithinCaller(Role role) {
        if (RoleUtil.hasRole(RoleConstants.SUPER_ADMIN)) {
            return;
        }
        delegationGuard.requireMayGrant(role.getPermissions().stream().map(com.kaknnea.pos.domain.Permission::getName).toList());
    }

    /** A general reaches only the users who share an ACTIVE store with them; a king reaches everyone. */
    private void requireSharesStore(User target) {
        if (storeAccess.hasAllStoresAccess()) {
            return;
        }
        java.util.Set<Long> myStores = storeAccess.usableStoreIds();
        boolean shared = !myStores.isEmpty() && userStoreRepository.findActiveUserIdsByStoreIds(myStores).contains(target.getId());
        if (!shared) {
            throw new AccessDeniedException("This user is not in your store");
        }
    }

    private java.util.Set<String> extraPermissionNames(Long userId) {
        return new java.util.TreeSet<>(jdbc.queryForList("select p.name from user_permissions up join permissions p on p.id = up.permission_id "
                + "where up.user_id = ?", String.class, userId));
    }

    private static String bare(String p) {
        return p.startsWith("PERM_") ? p.substring(5) : p;
    }

    @Transactional(readOnly = true)
    public UserDtos.UserPermissionsResponse getPermissions(Long id) {
        User user = userRepository.findById(id).orElseThrow(() -> new ApiException("User not found"));
        if (holds(user, RoleConstants.SUPER_ADMIN) && !RoleUtil.hasRole(RoleConstants.SUPER_ADMIN)) {
            throw new AccessDeniedException("Only a super administrator can view a SUPER_ADMIN account");
        }
        requireSharesStore(user);
        return permissionsResponse(user);
    }

    private UserDtos.UserPermissionsResponse permissionsResponse(User user) {
        java.util.Set<String> grantable = delegationGuard.grantable();
        UserDtos.UserPermissionsResponse out = new UserDtos.UserPermissionsResponse();
        out.setUserId(user.getId());
        out.setRoles(user.getRoles().stream().map(Role::getName).sorted().toList());
        out.setRolePermissions(user.getRoles().stream().flatMap(r -> r.getPermissions().stream())
                .map(com.kaknnea.pos.domain.Permission::getName).distinct().sorted().toList());
        out.setExtraPermissions(List.copyOf(extraPermissionNames(user.getId())));
        java.util.Set<String> grantableBare = grantable.stream().map(UserService::bare).collect(Collectors.toSet());
        out.setGrantable(permissionRepository.findAll().stream()
                .filter(p -> grantableBare.contains(bare(p.getName())))
                .sorted(java.util.Comparator.comparing(com.kaknnea.pos.domain.Permission::getName))
                .map(p -> {
                    UserDtos.PermissionOption o = new UserDtos.PermissionOption();
                    o.setName(p.getName());
                    o.setDescription(p.getDescription());
                    return o;
                }).toList());
        return out;
    }

    /**
     * Replaces the user's EXTRA permissions (on top of their role). The permissions that change - added or removed - must all be
     * ones the caller holds (a king is exempt); otherwise 403 "You cannot grant permissions you do not possess" and nothing is saved.
     * Permissions the role already gives are not stored. Audited per permission; the target's cached authorities are cleared.
     */
    @Transactional
    public UserDtos.UserPermissionsResponse setPermissions(Long id, UserDtos.UserPermissionsRequest request) {
        User user = userRepository.findById(id).orElseThrow(() -> new ApiException("User not found"));
        requireMayManage(user);
        requireSharesStore(user);
        java.util.Map<String, Long> catalogue = new java.util.HashMap<>();
        permissionRepository.findAll().forEach(p -> catalogue.put(p.getName(), p.getId()));
        java.util.Set<String> inRole = user.getRoles().stream().flatMap(r -> r.getPermissions().stream())
                .map(com.kaknnea.pos.domain.Permission::getName).collect(Collectors.toSet());
        java.util.Set<String> wanted = new java.util.TreeSet<>();
        if (request.getPermissions() != null) {
            for (String name : request.getPermissions()) {
                String actual = catalogue.containsKey(name) ? name
                        : catalogue.keySet().stream().filter(k -> bare(k).equals(bare(name))).findFirst()
                                .orElseThrow(() -> new ApiException("Unknown permission: " + name));
                if (!inRole.contains(actual)) {
                    wanted.add(actual);
                }
            }
        }
        java.util.Set<String> before = extraPermissionNames(user.getId());
        java.util.Set<String> added = new java.util.TreeSet<>(wanted);
        added.removeAll(before);
        java.util.Set<String> removed = new java.util.TreeSet<>(before);
        removed.removeAll(wanted);
        java.util.Set<String> changed = new java.util.TreeSet<>(added);
        changed.addAll(removed);
        delegationGuard.requireMayGrant(changed);
        Long actor = jdbc.queryForList("select id from users where email = ?", Long.class, SecurityUtil.currentUsername()).stream().findFirst().orElse(null);
        for (String p : removed) {
            jdbc.update("delete from user_permissions where user_id = ? and permission_id = ?", user.getId(), catalogue.get(p));
            roleAudit.log(null, user.getRoles().stream().map(Role::getName).findFirst().orElse(null), user.getId(), p, "REVOKE_USER", request.getReason());
        }
        for (String p : added) {
            jdbc.update("insert into user_permissions (user_id, permission_id, granted_by) values (?,?,?)", user.getId(), catalogue.get(p), actor);
            roleAudit.log(null, user.getRoles().stream().map(Role::getName).findFirst().orElse(null), user.getId(), p, "GRANT_USER", request.getReason());
        }
        authorityService.invalidate(user.getEmail());
        return permissionsResponse(user);
    }

    /**
     * Unlocks a staff account locked after failed sign-in attempts (clears failed_login_attempts & lockout_until)
     * and clears ONLY the AUTH rate-limit bucket for the user's last login IP and the caller's IP so they can sign in immediately.
     */
    @Transactional
    public UserDtos.UserResponse unlock(Long id, String callerIp) {
        User user = userRepository.findById(id).orElseThrow(() -> new ApiException("User not found"));
        requireMayManage(user);
        requireSharesStore(user);
        user.setFailedLoginAttempts(0);
        user.setLockoutUntil(null);
        User saved = userRepository.save(user);
        if (rateLimitFilter != null) {
            if (callerIp != null && !callerIp.isBlank()) {
                rateLimitFilter.resetBuckets(callerIp, "AUTH");
            }
            try {
                List<String> recentIps = jdbc.queryForList(
                        "select ip_address from login_audit where email = ? and ip_address is not null order by created_at desc limit 3",
                        String.class, user.getEmail());
                for (String ip : recentIps) {
                    if (ip != null && !ip.isBlank()) {
                        rateLimitFilter.resetBuckets(ip, "AUTH");
                    }
                }
            } catch (Exception ignored) {
                // login_audit lookup is best-effort
            }
        }
        String primaryRole = user.getRoles().stream().map(Role::getName).findFirst().orElse(null);
        roleAudit.log(null, primaryRole, user.getId(), "USERS_UNLOCK", "UNLOCK_USER", "account unlocked");
        return toResponse(saved);
    }

    private static final java.util.regex.Pattern USERNAME_PATTERN =
            java.util.regex.Pattern.compile("^[a-z0-9._-]{3,50}$");

    private String resolveNewUsername(String requested, String email) {
        if (requested != null && !requested.isBlank()) {
            String normalized = requested.trim().toLowerCase(java.util.Locale.ROOT);
            if (!USERNAME_PATTERN.matcher(normalized).matches()) {
                throw new ApiException("Username must be 3-50 characters and contain only lowercase letters, numbers, dots, underscores, or hyphens");
            }
            if (userRepository.findByUsernameIgnoreCase(normalized).isPresent()) {
                throw new ApiException("Username is already taken");
            }
            return normalized;
        }
        String local = email == null ? "user" : email.trim().toLowerCase(java.util.Locale.ROOT);
        int at = local.indexOf('@');
        if (at > 0) {
            local = local.substring(0, at);
        }
        local = local.replaceAll("[^a-z0-9._-]", "");
        if (local.length() < 3) {
            local = (local + "usr").substring(0, 3);
        }
        if (local.length() > 44) {
            local = local.substring(0, 44);
        }
        String candidate = local;
        int suffix = 1;
        while (userRepository.findByUsernameIgnoreCase(candidate).isPresent()) {
            candidate = local + "_" + suffix++;
        }
        return candidate;
    }

    /**
     * Allows SUPER_ADMIN (any user), OWNER (SYSTEM_ADMIN & org staff, never SUPER_ADMIN), or authorized
     * organization staff holding USERS_CREDENTIALS_MANAGE (within role hierarchy & store scope) to change
     * another user's username and/or password.
     */
    @Transactional
    public UserDtos.UserResponse updateCredentials(Long id, UserDtos.UserCredentialsUpdateRequest request, String callerIp) {
        User user = userRepository.findById(id).orElseThrow(() -> new ApiException("User not found"));
        requireMayManage(user);
        requireSharesStore(user);
        // SoD (C-08): SYSTEM_ADMIN administers but does not sell — prevent credential takeover of cash-handling staff.
        boolean callerIsOwnerOrVendor = com.kaknnea.pos.util.RoleUtil.hasRole("OWNER") || com.kaknnea.pos.util.RoleUtil.hasRole("SUPER_ADMIN");
        if (!callerIsOwnerOrVendor) {
            boolean targetHandlesCash = user.getRoles().stream()
                    .flatMap(r -> r.getPermissions().stream())
                    .map(com.kaknnea.pos.domain.Permission::getName)
                    .anyMatch(p -> "POS_REGISTER_SELL".equals(p) || "POS_REGISTER_PAY".equals(p)
                            || "POS_SALE".equals(p) || "POS_SELL".equals(p)
                            || "SHIFTS_CURRENT_OPEN".equals(p)
                            || "POS_RECEIPTS_REFUND".equals(p) || "POS_RECEIPTS_REFUND_APPROVE".equals(p)
                            || "POS_REFUND".equals(p) || "POS_RECEIPTS_VOID".equals(p));
            if (targetHandlesCash) {
                throw new org.springframework.security.access.AccessDeniedException(
                        "Only an Owner or Super Admin may reset credentials for cash-handling staff");
            }
        }

        boolean hasUsername = request.getUsername() != null && !request.getUsername().isBlank();
        boolean hasPassword = request.getNewPassword() != null && !request.getNewPassword().isBlank();
        if (!hasUsername && !hasPassword) {
            throw new ApiException("Provide a new username, a new password, or both");
        }

        StringBuilder summary = new StringBuilder();
        if (hasUsername) {
            String normalized = request.getUsername().trim().toLowerCase(java.util.Locale.ROOT);
            if (!USERNAME_PATTERN.matcher(normalized).matches()) {
                throw new ApiException("Username must be 3-50 characters and contain only lowercase letters, numbers, dots, underscores, or hyphens");
            }
            if (userRepository.existsByUsernameIgnoreCaseAndIdNot(normalized, user.getId())) {
                throw new ApiException("Username is already taken");
            }
            user.setUsername(normalized);
            summary.append("username");
        }

        if (hasPassword) {
            if (request.getNewPassword().length() < 6) {
                throw new ApiException("Password must be at least 6 characters");
            }
            user.setPasswordHash(passwordEncoder.encode(request.getNewPassword()));
            user.setTokenVersion(user.getTokenVersion() + 1);
            user.setFailedLoginAttempts(0);
            user.setLockoutUntil(null);
            if (!summary.isEmpty()) summary.append("+");
            summary.append("password");
        }

        User saved = userRepository.save(user);
        authorityService.invalidate(saved.getEmail());

        if (hasPassword) {
            if (rateLimitFilter != null && callerIp != null && !callerIp.isBlank()) {
                rateLimitFilter.resetBuckets(callerIp, "AUTH");
            }
            com.kaknnea.pos.websocket.LiveSessionRevocationEvent.publish(events,
                    com.kaknnea.pos.websocket.LiveSessionRevocationEvent.forUserSessionsBefore(
                            saved.getId(), saved.getTokenVersion(), "Password updated by administrator, sign in again"));
        }

        String primaryRole = saved.getRoles().stream().map(Role::getName).findFirst().orElse(null);
        String reason = (request.getReason() != null && !request.getReason().isBlank())
                ? summary + ": " + request.getReason().trim()
                : "updated " + summary;
        roleAudit.log(null, primaryRole, saved.getId(), "USERS_CREDENTIALS_MANAGE", "CHANGE_CREDENTIALS", reason);
        return toResponse(saved);
    }

    private UserDtos.UserResponse toResponse(User user) {
        UserDtos.UserResponse resp = new UserDtos.UserResponse();
        resp.setId(user.getId());
        resp.setEmail(user.getEmail());
        resp.setUsername(user.getUsername());
        resp.setFullName(user.getFullName());
        resp.setActive(user.isActive());
        resp.setRoles(user.getRoles().stream().map(Role::getName).collect(Collectors.toList()));
        resp.setAllStoresAccess(authorityService.snapshot(user.getEmail()).permissions()
                .contains(com.kaknnea.pos.security.AuthConstants.SYSTEM_GLOBAL_ACCESS));
        boolean locked = user.getLockoutUntil() != null && user.getLockoutUntil().isAfter(java.time.Instant.now());
        resp.setLocked(locked);
        resp.setLockoutUntil(locked ? user.getLockoutUntil() : null);
        return resp;
    }
}
