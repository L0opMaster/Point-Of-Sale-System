package com.kaknnea.pos.controller;

import com.kaknnea.pos.domain.Permission;
import com.kaknnea.pos.domain.Role;
import com.kaknnea.pos.dto.RolePermissionDtos;
import com.kaknnea.pos.repository.PermissionRepository;
import com.kaknnea.pos.repository.RoleRepository;
import com.kaknnea.pos.exception.ActionForbiddenException;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.security.AuthorityService;
import com.kaknnea.pos.security.RoleConstants;
import com.kaknnea.pos.service.HrPermissions;
import com.kaknnea.pos.service.ShiftPermissions;
import com.kaknnea.pos.service.RoleAuditService;
import com.kaknnea.pos.util.RoleUtil;
import org.springframework.security.access.AccessDeniedException;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.bind.annotation.*;

import java.util.List;
import java.util.Set;

@RestController
@RequestMapping("/api/roles")
public class RoleController {
    private final RoleRepository roleRepository;
    private final PermissionRepository permissionRepository;

    private final RoleAuditService roleAudit;
    private final AuthorityService authorityService;
    private final org.springframework.jdbc.core.JdbcTemplate jdbc;
    private final com.kaknnea.pos.security.PermissionDelegationGuard delegationGuard;
    private final com.kaknnea.pos.security.StoreAccessService storeAccess;

    public RoleController(RoleRepository roleRepository, PermissionRepository permissionRepository,
            RoleAuditService roleAudit, AuthorityService authorityService, org.springframework.jdbc.core.JdbcTemplate jdbc,
            com.kaknnea.pos.security.PermissionDelegationGuard delegationGuard,
            com.kaknnea.pos.security.StoreAccessService storeAccess) {
        this.storeAccess = storeAccess;
        this.delegationGuard = delegationGuard;
        this.jdbc = jdbc;
        this.roleRepository = roleRepository;
        this.permissionRepository = permissionRepository;
        this.roleAudit = roleAudit;
        this.authorityService = authorityService;
    }

    // Every guard answers to the V198 granular permission.
    private static final String VIEW = "hasAnyAuthority('PERM_ROLES_VIEW')";
    /** A role's permission list is what the role screen shows, so the view reads it too (the editor needs the edit right to save). */
    private static final String VIEW_PERMISSIONS = "hasAnyAuthority('PERM_ROLES_VIEW', 'PERM_ROLES_PERMISSIONS_EDIT')";
    private static final String EDIT = "hasAnyAuthority('PERM_ROLES_PERMISSIONS_EDIT')";
    private static final String AUDIT = "hasAnyAuthority('PERM_ROLES_AUDIT_VIEW')";
    private static final String GRANT_ALL = "hasAnyAuthority('PERM_ROLES_GRANT_ALL')";
    private static final String CREATE = "hasAnyAuthority('PERM_ROLES_CREATE')";

    /** A role name as stored: upper case, letters, digits and underscores, starting with a letter; the column holds 50. */
    private static final java.util.regex.Pattern ROLE_NAME = java.util.regex.Pattern.compile("[A-Z][A-Z0-9_]{1,49}");
    public static final String ROLE_NAME_TAKEN = "ROLE_NAME_TAKEN";
    public static final String ROLE_NAME_INVALID = "ROLE_NAME_INVALID";

    /**
     * What the caller may do about roles, decided here so no app has to look at role names: {@code editable} are the roles whose
     * permissions the caller may change, {@code assignable} the roles the caller may give to a user. OWNER is never editable;
     * SYSTEM_ADMIN is editable and assignable by an owner only (the same rules the PUT endpoints and UserService apply).
     * {@code lockedPermissions} the permissions the caller may neither add to a role nor remove from one, so an editor shows them locked.
     */
    @GetMapping("/access")
    @PreAuthorize(VIEW)
    public java.util.Map<String, List<String>> access() {
        boolean superAdmin = RoleUtil.hasRole(RoleConstants.SUPER_ADMIN);
        boolean owner = RoleUtil.hasRole(RoleConstants.OWNER);
        boolean topManagement = mayEditTemplates(); // role templates are shared by every store: a branch manager edits none
        List<String> editable = new java.util.ArrayList<>();
        List<String> assignable = new java.util.ArrayList<>();
        for (Role r : roleRepository.findAll()) {
            String n = r.getName();
            if (!superAdmin && RoleConstants.SUPER_ADMIN.equals(n)) {
                continue;
            }
            if (topManagement && !LOCKED_ROLES.contains(n) && (superAdmin || owner || !RoleConstants.SYSTEM_ADMIN.equals(n))) {
                editable.add(n);
            }
            if (superAdmin
                    || (owner && !RoleConstants.SUPER_ADMIN.equals(n))
                    || !RoleConstants.PROTECTED_ROLES.contains(n)) {
                assignable.add(n);
            }
        }
        List<String> locked = delegationGuard.lockedInfrastructurePermissions().stream().sorted().toList();
        return java.util.Map.of("editable", editable, "assignable", assignable, "lockedPermissions", locked);
    }

    /** Who changed which role or user role, when and why - newest first (role_permission_audit). */
    @GetMapping("/audit")
    @PreAuthorize(AUDIT)
    public List<java.util.Map<String, Object>> audit(@RequestParam(defaultValue = "200") int limit) {
        int n = Math.max(1, Math.min(limit, 1000));
        boolean superAdmin = RoleUtil.hasRole(RoleConstants.SUPER_ADMIN);
        if (superAdmin) {
            return jdbc.queryForList("select a.id, a.created_at as createdAt, a.action, a.role_name as roleName, a.permission_name as permission, "
                    + "a.user_id as userId, target.email as userEmail, actor.email as changedBy, a.reason "
                    + "from role_permission_audit a left join users actor on actor.id = a.actor_id left join users target on target.id = a.user_id "
                    + "order by a.created_at desc, a.id desc limit ?", n);
        }
        return jdbc.queryForList("select a.id, a.created_at as createdAt, a.action, a.role_name as roleName, a.permission_name as permission, "
                + "a.user_id as userId, target.email as userEmail, actor.email as changedBy, a.reason "
                + "from role_permission_audit a left join users actor on actor.id = a.actor_id left join users target on target.id = a.user_id "
                + "where (a.role_name is null or a.role_name <> 'SUPER_ADMIN') "
                + "and (a.user_id is null or not exists (select 1 from user_roles ur join roles r on r.id = ur.role_id where ur.user_id = a.user_id and r.name = 'SUPER_ADMIN')) "
                + "order by a.created_at desc, a.id desc limit ?", n);
    }

    private static final java.util.Set<String> LOCKED_ROLES = RoleConstants.LOCKED_ROLES;

    @GetMapping
    @PreAuthorize(VIEW)
    public List<Role> list() {
        boolean superAdmin = RoleUtil.hasRole(RoleConstants.SUPER_ADMIN);
        return roleRepository.findAll().stream()
                .filter(r -> superAdmin || !RoleConstants.SUPER_ADMIN.equals(r.getName()))
                .toList();
    }

    @GetMapping("/{id}/permissions")
    @PreAuthorize(VIEW_PERMISSIONS)
    public Set<Permission> rolePermissions(@PathVariable Long id) {
        Role role = roleRepository.findById(id).orElseThrow();
        if (RoleConstants.SUPER_ADMIN.equals(role.getName()) && !RoleUtil.hasRole(RoleConstants.SUPER_ADMIN)) {
            throw new AccessDeniedException("Only a super administrator can view SUPER_ADMIN permissions");
        }
        return role.getPermissions();
    }

    /**
     * A role is a template shared by every store, so only Top Management edits one: a caller who holds the permission (ROLES_PERMISSIONS_EDIT) AND may use every store ({@code StoreAccessService#hasAllStoresAccess}). No role name is consulted - as for the
     * company settings. A branch manager gives staff individual permissions instead (PUT /api/users/{id}/permissions). Reading roles stays open.
     */
    private boolean mayEditTemplates() {
        return ShiftPermissions.callerHoldsAny(HrPermissions.ROLES_PERMISSIONS_EDIT) && storeAccess.hasAllStoresAccess();
    }

    private void requireTopManagement(java.util.List<String> permissions) {
        if (!ShiftPermissions.callerHoldsAny(permissions) || !storeAccess.hasAllStoresAccess()) {
            throw new ActionForbiddenException("Only Top Management can modify global role templates. Please assign individual user permissions instead.");
        }
    }

    /**
     * Who may edit which role: nobody edits OWNER (what it holds is structural); a role-manager who is not an
     * OWNER does not edit SYSTEM_ADMIN (their own role). Every grant and revoke is written to role_permission_audit.
     */
    private Role requireEditable(Long id, java.util.List<String> permissions) {
        requireTopManagement(permissions);
        Role role = roleRepository.findById(id).orElseThrow(() -> new ApiException("Role not found"));
        if (LOCKED_ROLES.contains(role.getName())) {
            throw new AccessDeniedException("The " + role.getName() + " role cannot be edited");
        }
        if (RoleConstants.SYSTEM_ADMIN.equals(role.getName())
                && !(RoleUtil.hasRole(RoleConstants.SUPER_ADMIN) || RoleUtil.hasRole(RoleConstants.OWNER))) {
            throw new AccessDeniedException("Only an owner or super administrator can edit the SYSTEM_ADMIN role");
        }
        return role;
    }

    /**
     * Creates a role template (V204). Guarded by ROLES_CREATE AND the all-stores scope - templates are shared by every store, as for editing one.
     * The name is normalised ("store supervisor" -> STORE_SUPERVISOR) and must be unique ignoring case ({@code 409 ROLE_NAME_TAKEN}); a
     * protected name, or one that looks like an authority prefix, is refused ({@code 400 ROLE_NAME_INVALID}). The first permissions are optional
     * and pass the delegation rule (a non-king hands out only what they hold). The creation and every first grant go to role_permission_audit.
     */
    @PostMapping
    @PreAuthorize(CREATE)
    @Transactional
    public org.springframework.http.ResponseEntity<Role> create(@RequestBody RolePermissionDtos.RoleCreate request) {
        requireTopManagement(HrPermissions.ROLES_CREATE);
        String name = normalizeRoleName(request.getName());
        if (!ROLE_NAME.matcher(name).matches() || RoleConstants.PROTECTED_ROLES.contains(name) || name.startsWith("ROLE_") || name.startsWith("PERM_")) {
            throw new com.kaknnea.pos.exception.CodedApiException(ROLE_NAME_INVALID,
                    "A role name is 2 to 50 letters, digits or underscores, starts with a letter, and is not OWNER, SYSTEM_ADMIN or ROLE_/PERM_...");
        }
        if (roleRepository.findAll().stream().anyMatch(r -> r.getName().equalsIgnoreCase(name))) {
            throw new com.kaknnea.pos.exception.ConflictException(ROLE_NAME_TAKEN, "A role named " + name + " already exists");
        }
        Set<Permission> wanted = new java.util.LinkedHashSet<>();
        if (request.getPermissions() != null) {
            for (String p : request.getPermissions()) {
                wanted.add(permissionRepository.findByName(p).orElseThrow(() -> new ApiException("Unknown permission: " + p)));
            }
        }
        delegationGuard.requireMayGrant(wanted.stream().map(Permission::getName).toList());
        Role role = new Role();
        role.setName(name);
        role.getPermissions().addAll(wanted);
        Role saved;
        try {
            saved = roleRepository.saveAndFlush(role);
        } catch (org.springframework.dao.DataIntegrityViolationException e) {
            // another request created the same name in between: the unique key decides
            throw new com.kaknnea.pos.exception.ConflictException(ROLE_NAME_TAKEN, "A role named " + name + " already exists");
        }
        roleAudit.log(saved.getId(), saved.getName(), null, null, "CREATE", request.getReason());
        for (String p : wanted.stream().map(Permission::getName).collect(java.util.stream.Collectors.toCollection(java.util.TreeSet::new))) {
            roleAudit.log(saved.getId(), saved.getName(), null, p, "GRANT", request.getReason());
        }
        return org.springframework.http.ResponseEntity.status(org.springframework.http.HttpStatus.CREATED).body(saved);
    }

    /** "store supervisor" / "Store-Supervisor" -> STORE_SUPERVISOR. */
    static String normalizeRoleName(String raw) {
        return raw == null ? "" : raw.trim().replaceAll("[\\s-]+", "_").toUpperCase(java.util.Locale.ROOT);
    }

    @PutMapping("/{id}/permissions")
    @PreAuthorize(EDIT)
    @Transactional
    public Role updatePermissions(@PathVariable Long id, @RequestBody RolePermissionDtos.RolePermissionUpdate request) {
        Role role = requireEditable(id, HrPermissions.ROLES_PERMISSIONS_EDIT);
        Set<String> before = role.getPermissions().stream().map(Permission::getName).collect(java.util.stream.Collectors.toCollection(java.util.TreeSet::new));
        Set<Permission> wanted = new java.util.LinkedHashSet<>();
        if (request.getPermissions() != null) {
            for (String name : request.getPermissions()) {
                wanted.add(permissionRepository.findByName(name).orElseThrow(() -> new ApiException("Unknown permission: " + name)));
            }
        }
        requireMayChange(before, wanted);
        return replace(role, wanted, before, request.getReason());
    }

    /** Subset rule: a non-king may add or remove only permissions they hold, so they cannot widen a role past themselves. */
    private void requireMayChange(Set<String> before, Set<Permission> wanted) {
        Set<String> after = wanted.stream().map(Permission::getName).collect(java.util.stream.Collectors.toSet());
        Set<String> changed = new java.util.TreeSet<>(after);
        changed.addAll(before);
        Set<String> same = new java.util.HashSet<>(after);
        same.retainAll(before);
        changed.removeAll(same);
        delegationGuard.requireMayGrant(changed);
    }

    @PutMapping("/{id}/permissions/grant-all")
    @PreAuthorize(GRANT_ALL)
    @Transactional
    public Role grantAllPermissionsToRole(@PathVariable Long id) {
        Role role = requireEditable(id, HrPermissions.ROLES_GRANT_ALL);
        Set<String> before = role.getPermissions().stream().map(Permission::getName).collect(java.util.stream.Collectors.toCollection(java.util.TreeSet::new));
        java.util.LinkedHashSet<Permission> all = new java.util.LinkedHashSet<>(permissionRepository.findAll());
        if (!delegationGuard.mayGrantInfrastructure()) {
            // "all" is everything this caller may hand out; what the role already holds stays
            all.removeIf(p -> com.kaknnea.pos.security.InfrastructurePermissions.contains(p.getName())
                    && !delegationGuard.mayGrantInfrastructurePermission(p.getName())
                    && !before.contains(p.getName()));
        }
        requireMayChange(before, all);
        return replace(role, all, before, "grant all");
    }

    private Role replace(Role role, Set<Permission> wanted, Set<String> before, String reason) {
        Set<String> after = wanted.stream().map(Permission::getName).collect(java.util.stream.Collectors.toCollection(java.util.TreeSet::new));
        role.getPermissions().clear();
        role.getPermissions().addAll(wanted);
        Role saved = roleRepository.save(role);
        for (String p : after) {
            if (!before.contains(p)) {
                roleAudit.log(role.getId(), role.getName(), null, p, "GRANT", reason);
            }
        }
        for (String p : before) {
            if (!after.contains(p)) {
                roleAudit.log(role.getId(), role.getName(), null, p, "REVOKE", reason);
            }
        }
        authorityService.invalidateAll();
        return saved;
    }
    // The "grant every permission to every role" endpoint (PUT /api/roles/permissions/grant-all) is removed: one call could
    // hand a cashier the owner's powers and was not audited.
}
