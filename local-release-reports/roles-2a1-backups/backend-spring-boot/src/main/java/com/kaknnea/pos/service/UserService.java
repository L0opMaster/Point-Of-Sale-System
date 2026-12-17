package com.kaknnea.pos.service;

import com.kaknnea.pos.domain.Role;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.dto.UserDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.RoleRepository;
import com.kaknnea.pos.repository.UserRepository;
import com.kaknnea.pos.security.AuthorityService;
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

    public List<UserDtos.UserResponse> list() {
        return userRepository.findAll().stream().map(this::toResponse).collect(Collectors.toList());
    }

    public UserDtos.UserResponse create(UserDtos.UserCreateRequest request) {
        if (userRepository.findByEmail(request.getEmail()).isPresent()) {
            throw new ApiException("Email already exists");
        }
        User user = new User();
        user.setEmail(request.getEmail());
        user.setFullName(request.getFullName());
        user.setPasswordHash(passwordEncoder.encode(request.getPassword()));
        if (request.getRoles() != null) {
            for (String r : request.getRoles()) {
                Role role = roleRepository.findByName(r).orElseThrow(() -> new ApiException("Role not found: " + r));
                user.getRoles().add(role);
            }
        }
        return toResponse(userRepository.save(user));
    }

    @Autowired private JdbcTemplate jdbc;
    @Autowired private AuthorityService authorityService;
    @Autowired private RoleAuditService roleAudit;

    private static final java.util.Set<String> PROTECTED_ROLES = java.util.Set.of("OWNER", "SYSTEM_ADMIN");

    private boolean holds(User u, String role) {
        return u.getRoles().stream().anyMatch(r -> role.equals(r.getName()));
    }

    /** Active users holding the OWNER role, not counting {@code exceptUserId}. */
    private int otherActiveOwners(Long exceptUserId) {
        return jdbc.queryForObject("select count(*) from users u join user_roles ur on ur.user_id = u.id join roles r on r.id = ur.role_id "
                + "where r.name = 'OWNER' and u.active = 1 and u.id <> ?", Integer.class, exceptUserId);
    }

    /** Only an OWNER may touch an OWNER or SYSTEM_ADMIN account; nobody may change their own roles or status. */
    private void requireMayManage(User target) {
        String me = SecurityUtil.currentUsername();
        if (me != null && me.equalsIgnoreCase(target.getEmail())) {
            throw new AccessDeniedException("You cannot change your own roles or status");
        }
        if (PROTECTED_ROLES.stream().anyMatch(r -> holds(target, r)) && !RoleUtil.hasRole("OWNER")) {
            throw new AccessDeniedException("Only an owner can change an owner or system administrator account");
        }
    }

    @Transactional
    public UserDtos.UserResponse setStatus(Long id, boolean active) {
        User user = userRepository.findById(id).orElseThrow(() -> new ApiException("User not found"));
        requireMayManage(user);
        if (!active && user.isActive() && holds(user, "OWNER") && otherActiveOwners(user.getId()) == 0) {
            throw new ApiException("The last active owner cannot be disabled");
        }
        if (user.isActive() != active) {
            // disabling ends every session at once; re-enabling must not revive tokens issued before the disable
            user.setTokenVersion(user.getTokenVersion() + 1);
        }
        user.setActive(active);
        UserDtos.UserResponse out = toResponse(userRepository.save(user));
        authorityService.invalidate(user.getEmail());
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
        if (PROTECTED_ROLES.contains(role.getName()) && !RoleUtil.hasRole("OWNER")) {
            throw new AccessDeniedException("Only an owner can give the " + role.getName() + " role");
        }
        if (holds(user, "OWNER") && !"OWNER".equals(role.getName()) && user.isActive() && otherActiveOwners(user.getId()) == 0) {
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

    private UserDtos.UserResponse toResponse(User user) {
        UserDtos.UserResponse resp = new UserDtos.UserResponse();
        resp.setId(user.getId());
        resp.setEmail(user.getEmail());
        resp.setFullName(user.getFullName());
        resp.setActive(user.isActive());
        resp.setRoles(user.getRoles().stream().map(Role::getName).collect(Collectors.toList()));
        return resp;
    }
}
