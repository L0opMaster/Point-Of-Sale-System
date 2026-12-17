package com.kaknnea.pos.service;

import com.kaknnea.pos.domain.LoginAudit;
import com.kaknnea.pos.domain.Permission;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.domain.Device;
import com.kaknnea.pos.dto.AuthDtos;
import com.kaknnea.pos.dto.SecurityDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.DeviceRepository;
import com.kaknnea.pos.repository.LoginAuditRepository;
import com.kaknnea.pos.repository.PermissionRepository;
import com.kaknnea.pos.repository.PasswordResetTokenRepository;
import com.kaknnea.pos.repository.UserRepository;
import com.kaknnea.pos.security.JwtUtil;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Service;

import java.time.Instant;
import java.util.UUID;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.stream.Collectors;

@Service
public class AuthService {
    private final UserRepository userRepository;
    private final PasswordEncoder passwordEncoder;
    private final JwtUtil jwtUtil;
    private final LoginAuditRepository loginAuditRepository;
    private final PasswordResetTokenRepository passwordResetTokenRepository;
    private final DeviceRepository deviceRepository;
    private final PermissionRepository permissionRepository;

    /** Optional (a service built by hand in a unit test has none): tells the live WebSocket registry which sockets to end. */
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private org.springframework.context.ApplicationEventPublisher events;

    /** Optional (plain unit tests build AuthService by hand): provides effective permissions including per-user overrides. */
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private com.kaknnea.pos.security.AuthorityService authorityService;

    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private FeatureModuleService featureModuleService;

    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private com.kaknnea.pos.repository.UserStoreRepository userStoreRepository;

    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private com.kaknnea.pos.repository.StoreRepository storeRepository;

    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private PlatformSecurityPolicyService platformSecurityPolicyService;

    @org.springframework.beans.factory.annotation.Value("${app.security.require-device-placement:false}")
    private boolean requireDevicePlacement = false;

    @org.springframework.beans.factory.annotation.Value("${app.security.require-terminal-id:true}")
    private boolean requireTerminalId = true;

    public AuthService(UserRepository userRepository, PasswordEncoder passwordEncoder, JwtUtil jwtUtil,
                       LoginAuditRepository loginAuditRepository, PasswordResetTokenRepository passwordResetTokenRepository,
                       DeviceRepository deviceRepository, PermissionRepository permissionRepository) {
        this.userRepository = userRepository;
        this.passwordEncoder = passwordEncoder;
        this.jwtUtil = jwtUtil;
        this.loginAuditRepository = loginAuditRepository;
        this.passwordResetTokenRepository = passwordResetTokenRepository;
        this.deviceRepository = deviceRepository;
        this.permissionRepository = permissionRepository;
    }

    private static final java.util.regex.Pattern USERNAME_PATTERN =
            java.util.regex.Pattern.compile("^[a-z0-9._-]{3,50}$");

    public AuthDtos.LoginResponse login(AuthDtos.LoginRequest request, String ip, String userAgent) {
        String identifier = request.getEmail() == null ? "" : request.getEmail().trim();
        User user;
        if (identifier.contains("@")) {
            user = userRepository.findByEmail(identifier)
                    .or(() -> userRepository.findByEmailIgnoreCase(identifier))
                    .orElse(null);
        } else {
            user = userRepository.findByUsernameIgnoreCase(identifier)
                    .or(() -> userRepository.findByEmail(identifier))
                    .or(() -> userRepository.findByEmailIgnoreCase(identifier))
                    .orElse(null);
        }
        if (user == null) {
            logLogin(null, identifier, false, ip, userAgent);
            throw new ApiException("Invalid credentials");
        }
        if (user.getLockoutUntil() != null && user.getLockoutUntil().isAfter(Instant.now())) {
            logLogin(user, user.getEmail(), false, ip, userAgent);
            throw new ApiException("Account locked. Try again later.");
        }
        if (!user.isActive()) {
            logLogin(user, user.getEmail(), false, ip, userAgent);
            // Return the same generic message as unknown email / bad password to avoid staff account enumeration.
            throw new ApiException("Invalid credentials");
        }
        if (!passwordEncoder.matches(request.getPassword(), user.getPasswordHash())) {
            user.setFailedLoginAttempts(user.getFailedLoginAttempts() + 1);
            if (user.getFailedLoginAttempts() >= 5) {
                user.setLockoutUntil(Instant.now().plusSeconds(15 * 60));
                user.setFailedLoginAttempts(0);
            }
            userRepository.save(user);
            logLogin(user, user.getEmail(), false, ip, userAgent);
            throw new ApiException("Invalid credentials");
        }
        user.setFailedLoginAttempts(0);
        user.setLockoutUntil(null);
        user.setLastLoginAt(Instant.now());
        String normalizedTerminalId = request.getTerminalId() == null ? null : request.getTerminalId().trim();
        if (normalizedTerminalId != null && normalizedTerminalId.isEmpty()) {
            normalizedTerminalId = null;
        }
        if (normalizedTerminalId != null) {
            // a terminated device stays terminated: signing in must not switch it back on (upsertDevice marks a device active)
            Device existingDevice = deviceRepository.findByTerminalId(normalizedTerminalId).orElse(null);
            if (existingDevice != null && !existingDevice.isActive()) {
                logLogin(user, user.getEmail(), false, ip, userAgent);
                throw new com.kaknnea.pos.exception.CodedApiException("DEVICE_TERMINATED", "This device has been terminated and can no longer sign in");
            }
            if (existingDevice != null) {
                Long deviceStoreId = existingDevice.getRegister() != null && existingDevice.getRegister().getStore() != null
                        ? existingDevice.getRegister().getStore().getId()
                        : (existingDevice.getStore() != null ? existingDevice.getStore().getId() : null);
                if (deviceStoreId != null && userStoreRepository != null && user.getId() != null) {
                    if (!hasGlobalStoreAccess(user)) {
                        var assignedStores = userStoreRepository.findActiveStoreIdsByUserId(user.getId());
                        if (!assignedStores.isEmpty() && !assignedStores.contains(deviceStoreId)) {
                            logLogin(user, user.getEmail(), false, ip, userAgent);
                            throw new com.kaknnea.pos.exception.CodedApiException("DEVICE_STORE_MISMATCH",
                                    "You are not assigned to this device's store");
                        }
                    }
                }
            }
            user.setLastLoginTerminal(normalizedTerminalId);
            upsertDevice(user, normalizedTerminalId);
        }
        userRepository.save(user);
        var roles = user.getRoles().stream().map(r -> r.getName()).collect(Collectors.toList());
        List<String> permissionList;
        if (authorityService != null) {
            permissionList = List.copyOf(authorityService.snapshot(user.getEmail()).permissions());
        } else {
            var permissions = new LinkedHashSet<>(user.getRoles().stream()
                    .flatMap(r -> r.getPermissions().stream())
                    .map(Permission::getName)
                    .collect(Collectors.toSet()));
            // The OWNER role holds every permission but the infrastructure ones. (ADMIN does not exist; SYSTEM_ADMIN administers but does not sell.)
            if (roles.stream().anyMatch("OWNER"::equals)) {
                permissions.addAll(permissionRepository.findAll().stream().map(Permission::getName)
                        .filter(p -> !com.kaknnea.pos.security.InfrastructurePermissions.contains(p)).toList());
            }
            permissionList = List.copyOf(permissions);
        }
        if (normalizedTerminalId == null && requireTerminalId) {
            boolean canUseWebClient = roles.contains("OWNER") || roles.contains("SUPER_ADMIN")
                    || permissionList.contains("BACKOFFICE_ACCESS")
                    || permissionList.contains("SYSTEM_GLOBAL_ACCESS");
            if (!canUseWebClient) {
                logLogin(user, user.getEmail(), false, ip, userAgent);
                throw new com.kaknnea.pos.exception.CodedApiException(
                        com.kaknnea.pos.security.ClientIdentityPolicy.TERMINAL_ID_REQUIRED,
                        "This account must sign in from an identified device (terminalId)");
            }
        }
        // Keep the JWT compact: JwtAuthFilter loads effective permissions from AuthorityService on each request,
        // while the login JSON body delivers the full permission list to the client.
        String token = jwtUtil.generateToken(user.getEmail(), roles, List.of(), normalizedTerminalId, user.getTokenVersion());
        AuthDtos.LoginResponse response = new AuthDtos.LoginResponse();
        response.setToken(token);
        AuthDtos.UserResponse userResponse = new AuthDtos.UserResponse();
        userResponse.setId(user.getId());
        userResponse.setEmail(user.getEmail());
        userResponse.setUsername(user.getUsername());
        userResponse.setFullName(user.getFullName());
        userResponse.setRoles(roles);
        userResponse.setPermissions(permissionList);
        if (featureModuleService != null) {
            userResponse.setEnabledModules(featureModuleService.enabledModuleKeys());
        }
        if (platformSecurityPolicyService != null) {
            var snap = platformSecurityPolicyService.currentSnapshot();
            if (snap != null) {
                userResponse.setRequireDevicePlacement(snap.requireDevicePlacement());
                userResponse.setRequireDeviceRegisterBinding(snap.requireDeviceRegisterBinding());
                userResponse.setShowPosDeviceControls(snap.showPosDeviceControls());
                userResponse.setRequireDeviceSecret(snap.requireDeviceSecret());
            } else {
                userResponse.setRequireDevicePlacement(platformSecurityPolicyService.isRequireDevicePlacement());
                userResponse.setRequireDeviceRegisterBinding(platformSecurityPolicyService.isRequireDeviceRegisterBinding());
                userResponse.setShowPosDeviceControls(platformSecurityPolicyService.isShowPosDeviceControls());
                userResponse.setRequireDeviceSecret(platformSecurityPolicyService.isRequireDeviceSecret());
            }
        } else {
            userResponse.setRequireDevicePlacement(requireDevicePlacement);
        }
        response.setUser(userResponse);
        logLogin(user, user.getEmail(), true, ip, userAgent);
        return response;
    }

    /** The user's token version just went up: every live feed opened with an older token ends as soon as this commits. */
    private void endLiveSessions(User user, String reason) {
        com.kaknnea.pos.websocket.LiveSessionRevocationEvent.publish(events,
                com.kaknnea.pos.websocket.LiveSessionRevocationEvent.forUserSessionsBefore(user.getId(), user.getTokenVersion(), reason));
    }

    private boolean hasGlobalStoreAccess(User user) {
        boolean byRole = user.getRoles().stream()
                .anyMatch(r -> "OWNER".equals(r.getName()) || "SUPER_ADMIN".equals(r.getName()));
        if (byRole) {
            return true;
        }
        if (authorityService != null) {
            return authorityService.snapshot(user.getEmail()).permissions().contains("SYSTEM_GLOBAL_ACCESS");
        }
        return user.getRoles().stream()
                .anyMatch(r -> r.getPermissions().stream()
                        .anyMatch(p -> "SYSTEM_GLOBAL_ACCESS".equals(p.getName())));
    }

    private void upsertDevice(User user, String terminalId) {
        Device device = deviceRepository.findByTerminalId(terminalId).orElseGet(Device::new);
        device.setTerminalId(terminalId);
        device.setUser(user);
        device.setLastSeenAt(Instant.now());
        device.setActive(true);
        if (device.getName() == null) {
            device.setName("Terminal " + terminalId);
        }
        // Device auto-placement policy (V221 / V222):
        // - Single-store deployment: auto-place into that sole store (if permitted for the user).
        // - Multi-store with strictPlacement OFF (flexible): auto-place non-global assigned staff into one of their own
        //   assigned stores (preventing DEVICE_STORE_MISMATCH self-lockout). Keep global-access accounts (OWNER /
        //   SUPER_ADMIN) unplaced so they can freely switch stores without being locked to Store 1 by hasTrustedDevice().
        // - Multi-store with strictPlacement ON: leave device.store null until Admin/Owner assigns its branch.
        if (device.getRegister() == null && device.getStore() == null && storeRepository != null) {
            boolean strictPlacement = platformSecurityPolicyService != null
                    ? platformSecurityPolicyService.isRequireDevicePlacement()
                    : requireDevicePlacement;
            var allStores = storeRepository.findAll().stream()
                    .sorted(java.util.Comparator.comparing(
                            com.kaknnea.pos.domain.Store::getId,
                            java.util.Comparator.nullsLast(java.util.Comparator.naturalOrder())))
                    .toList();
            List<Long> assigned = (userStoreRepository != null && user.getId() != null)
                    ? userStoreRepository.findActiveStoreIdsByUserId(user.getId())
                    : List.of();
            boolean globalAccess = hasGlobalStoreAccess(user);

            if (allStores.size() == 1) {
                var soleStore = allStores.get(0);
                if (globalAccess || assigned.isEmpty() || assigned.contains(soleStore.getId())) {
                    device.setStore(soleStore);
                }
            } else if (!strictPlacement && !globalAccess && !assigned.isEmpty()) {
                var matched = allStores.stream()
                        .filter(s -> s.getId() != null && assigned.contains(s.getId()))
                        .findFirst()
                        .or(() -> storeRepository.findById(assigned.get(0)));
                matched.ifPresent(device::setStore);
            }
        }
        deviceRepository.save(device);
    }

    private void logLogin(User user, String email, boolean success, String ip, String userAgent) {
        LoginAudit audit = new LoginAudit();
        audit.setUser(user);
        audit.setEmail(email);
        audit.setSuccess(success);
        audit.setIpAddress(ip);
        audit.setUserAgent(userAgent);
        loginAuditRepository.save(audit);
    }

    /**
     * Containment: this public, unauthenticated endpoint used to return the reset token itself and to answer an unknown
     * email with "User not found". It now does neither: it looks nobody up, creates and stores no token, and answers
     * every request that reaches it identically (so the response says nothing about whether an account exists). No
     * delivery channel exists yet, so email recovery is honestly reported as unavailable. The "token" field stays in the
     * response shape, always null.
     */
    public SecurityDtos.PasswordResetResponse requestPasswordReset(SecurityDtos.PasswordResetRequest request) {
        SecurityDtos.PasswordResetResponse resp = new SecurityDtos.PasswordResetResponse();
        resp.setToken(null);
        resp.setMessage("Password recovery by email is currently unavailable. Please contact an administrator.");
        return resp;
    }

    @org.springframework.transaction.annotation.Transactional
    public SecurityDtos.PasswordResetResponse resetPassword(SecurityDtos.PasswordResetConfirm request) {
        var token = passwordResetTokenRepository.findByToken(request.getToken())
                .orElseThrow(() -> new ApiException("Invalid token"));
        if (token.isUsed() || token.getExpiresAt().isBefore(Instant.now())) {
            throw new ApiException("Token expired or used");
        }
        User user = token.getUser();
        user.setPasswordHash(passwordEncoder.encode(request.getNewPassword()));
        user.setTokenVersion(user.getTokenVersion() + 1); // every existing session of this user ends
        userRepository.save(user);
        endLiveSessions(user, "Password reset, sign in again");
        token.setUsed(true);
        passwordResetTokenRepository.save(token);
        SecurityDtos.PasswordResetResponse resp = new SecurityDtos.PasswordResetResponse();
        resp.setMessage("Password reset successful");
        return resp;
    }

    @org.springframework.transaction.annotation.Transactional
    public SecurityDtos.PasswordResetResponse changePassword(String email, SecurityDtos.PasswordChangeRequest request) {
        User user = userRepository.findByEmail(email).orElseThrow(() -> new ApiException("User not found"));
        if (!passwordEncoder.matches(request.getCurrentPassword(), user.getPasswordHash())) {
            throw new ApiException("Current password is incorrect");
        }
        if (passwordEncoder.matches(request.getNewPassword(), user.getPasswordHash())) {
            throw new ApiException("New password must be different from the current password");
        }

        user.setPasswordHash(passwordEncoder.encode(request.getNewPassword()));
        user.setTokenVersion(user.getTokenVersion() + 1); // every existing session of this user ends, including this one
        user.setFailedLoginAttempts(0);
        user.setLockoutUntil(null);
        userRepository.save(user);
        endLiveSessions(user, "Password changed, sign in again");

        SecurityDtos.PasswordResetResponse resp = new SecurityDtos.PasswordResetResponse();
        resp.setMessage("Password changed successfully");
        return resp;
    }

    @org.springframework.transaction.annotation.Transactional
    public SecurityDtos.UsernameChangeResponse changeUsername(String email, SecurityDtos.UsernameChangeRequest request) {
        User user = userRepository.findByEmail(email)
                .or(() -> userRepository.findByEmailIgnoreCase(email))
                .orElseThrow(() -> new ApiException("User not found"));
        if (!passwordEncoder.matches(request.getCurrentPassword(), user.getPasswordHash())) {
            throw new ApiException("Current password is incorrect");
        }
        String normalized = request.getNewUsername() == null ? "" : request.getNewUsername().trim().toLowerCase(java.util.Locale.ROOT);
        if (!USERNAME_PATTERN.matcher(normalized).matches()) {
            throw new ApiException("Username must be 3-50 characters and contain only lowercase letters, numbers, dots, underscores, or hyphens");
        }
        if (user.getUsername() != null && user.getUsername().equalsIgnoreCase(normalized)) {
            throw new ApiException("New username must be different from the current username");
        }
        if (userRepository.existsByUsernameIgnoreCaseAndIdNot(normalized, user.getId())) {
            throw new ApiException("Username is already taken");
        }
        user.setUsername(normalized);
        userRepository.save(user);

        SecurityDtos.UsernameChangeResponse resp = new SecurityDtos.UsernameChangeResponse();
        resp.setUsername(normalized);
        resp.setMessage("Username changed successfully");
        return resp;
    }
}
