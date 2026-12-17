package com.kaknnea.pos.service;

import com.kaknnea.pos.domain.Role;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.dto.AuthDtos;
import com.kaknnea.pos.dto.SecurityDtos;
import com.kaknnea.pos.dto.UserDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.DeviceRepository;
import com.kaknnea.pos.repository.LoginAuditRepository;
import com.kaknnea.pos.repository.PasswordResetTokenRepository;
import com.kaknnea.pos.repository.PermissionRepository;
import com.kaknnea.pos.repository.RoleRepository;
import com.kaknnea.pos.repository.UserRepository;
import com.kaknnea.pos.repository.UserStoreRepository;
import com.kaknnea.pos.security.AuthorityService;
import com.kaknnea.pos.security.JwtUtil;
import com.kaknnea.pos.security.StoreAccessService;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.security.access.AccessDeniedException;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.security.crypto.bcrypt.BCryptPasswordEncoder;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.test.util.ReflectionTestUtils;

import java.time.Instant;
import java.util.List;
import java.util.Optional;
import java.util.Set;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.Mockito.*;

class UserCredentialsAndUsernameTest {

    private UserRepository userRepository;
    private RoleRepository roleRepository;
    private PasswordEncoder passwordEncoder;
    private AuthService authService;
    private UserService userService;
    private AuthorityService authorityService;
    private StoreAccessService storeAccessService;
    private UserStoreRepository userStoreRepository;
    private RoleAuditService roleAuditService;

    @BeforeEach
    void setUp() {
        userRepository = mock(UserRepository.class);
        roleRepository = mock(RoleRepository.class);
        passwordEncoder = new BCryptPasswordEncoder();
        JwtUtil jwtUtil = mock(JwtUtil.class);
        when(jwtUtil.generateToken(anyString(), any(), any(), any(), anyInt())).thenReturn("mock-jwt");

        LoginAuditRepository loginAuditRepo = mock(LoginAuditRepository.class);
        PasswordResetTokenRepository resetRepo = mock(PasswordResetTokenRepository.class);
        DeviceRepository deviceRepo = mock(DeviceRepository.class);
        PermissionRepository permRepo = mock(PermissionRepository.class);

        authService = new AuthService(userRepository, passwordEncoder, jwtUtil, loginAuditRepo, resetRepo, deviceRepo, permRepo);

        userService = new UserService(userRepository, roleRepository, passwordEncoder);
        authorityService = mock(AuthorityService.class);
        when(authorityService.snapshot(anyString())).thenReturn(
                new AuthorityService.Snapshot(List.of("CASHIER"), Set.of()));
        storeAccessService = mock(StoreAccessService.class);
        userStoreRepository = mock(UserStoreRepository.class);
        roleAuditService = mock(RoleAuditService.class);

        ReflectionTestUtils.setField(userService, "authorityService", authorityService);
        ReflectionTestUtils.setField(userService, "storeAccess", storeAccessService);
        ReflectionTestUtils.setField(userService, "userStoreRepository", userStoreRepository);
        ReflectionTestUtils.setField(userService, "roleAudit", roleAuditService);

        when(userRepository.save(any(User.class))).thenAnswer(inv -> inv.getArgument(0));
    }

    @AfterEach
    void tearDown() {
        SecurityContextHolder.clearContext();
    }

    private User makeUser(Long id, String email, String username, String rawPassword, String roleName) {
        User u = new User();
        u.setId(id);
        u.setEmail(email);
        u.setUsername(username);
        u.setFullName(roleName + " User");
        u.setPasswordHash(passwordEncoder.encode(rawPassword));
        u.setActive(true);
        Role r = new Role();
        r.setId(id);
        r.setName(roleName);
        u.getRoles().add(r);
        return u;
    }

    private void authenticateAs(String email, String role) {
        SecurityContextHolder.getContext().setAuthentication(
                new UsernamePasswordAuthenticationToken(email, null, List.of(
                        new SimpleGrantedAuthority("ROLE_" + role),
                        new SimpleGrantedAuthority("PERM_USERS_CREDENTIALS_MANAGE")
                ))
        );
    }

    @Test
    void loginWorksWithShortUsernameAndWithEmail() {
        User owner = makeUser(1L, "owner@store.com", "owner", "Secret123!", "OWNER");
        when(userRepository.findByUsernameIgnoreCase("OWNER")).thenReturn(Optional.of(owner));
        when(userRepository.findByEmail("owner@store.com")).thenReturn(Optional.of(owner));

        AuthDtos.LoginRequest byUsername = new AuthDtos.LoginRequest();
        byUsername.setEmail("OWNER");
        byUsername.setPassword("Secret123!");
        AuthDtos.LoginResponse r1 = authService.login(byUsername, "127.0.0.1", "test");
        assertEquals("owner", r1.getUser().getUsername());
        assertEquals("owner@store.com", r1.getUser().getEmail());

        AuthDtos.LoginRequest byEmail = new AuthDtos.LoginRequest();
        byEmail.setEmail("owner@store.com");
        byEmail.setPassword("Secret123!");
        AuthDtos.LoginResponse r2 = authService.login(byEmail, "127.0.0.1", "test");
        assertEquals("owner", r2.getUser().getUsername());
    }

    @Test
    void selfServiceChangeUsernameValidatesPasswordFormatAndUniqueness() {
        User cashier = makeUser(2L, "cashier@store.com", "cashier1", "Pass1234", "CASHIER");
        when(userRepository.findByEmail("cashier@store.com")).thenReturn(Optional.of(cashier));
        when(userRepository.existsByUsernameIgnoreCaseAndIdNot("taken_name", 2L)).thenReturn(true);
        when(userRepository.existsByUsernameIgnoreCaseAndIdNot("cashier_new", 2L)).thenReturn(false);

        // Wrong password
        SecurityDtos.UsernameChangeRequest badPw = new SecurityDtos.UsernameChangeRequest();
        badPw.setCurrentPassword("wrong");
        badPw.setNewUsername("cashier_new");
        assertThrows(ApiException.class, () -> authService.changeUsername("cashier@store.com", badPw));

        // Invalid format (space)
        SecurityDtos.UsernameChangeRequest badFmt = new SecurityDtos.UsernameChangeRequest();
        badFmt.setCurrentPassword("Pass1234");
        badFmt.setNewUsername("bad name!");
        assertThrows(ApiException.class, () -> authService.changeUsername("cashier@store.com", badFmt));

        // Duplicate username
        SecurityDtos.UsernameChangeRequest dup = new SecurityDtos.UsernameChangeRequest();
        dup.setCurrentPassword("Pass1234");
        dup.setNewUsername("taken_name");
        assertThrows(ApiException.class, () -> authService.changeUsername("cashier@store.com", dup));

        // Valid change
        SecurityDtos.UsernameChangeRequest ok = new SecurityDtos.UsernameChangeRequest();
        ok.setCurrentPassword("Pass1234");
        ok.setNewUsername("Cashier_New");
        SecurityDtos.UsernameChangeResponse resp = authService.changeUsername("cashier@store.com", ok);
        assertEquals("cashier_new", resp.getUsername());
        assertEquals("cashier_new", cashier.getUsername());
    }

    @Test
    void superAdminCanChangeOwnerCredentialsAndBumpsTokenVersion() {
        authenticateAs("superadmin@vendor.com", "SUPER_ADMIN");
        when(storeAccessService.hasAllStoresAccess()).thenReturn(true);

        User owner = makeUser(10L, "owner@store.com", "owner", "OldPass1", "OWNER");
        owner.setFailedLoginAttempts(4);
        owner.setLockoutUntil(Instant.now().plusSeconds(600));
        when(userRepository.findById(10L)).thenReturn(Optional.of(owner));
        when(userRepository.existsByUsernameIgnoreCaseAndIdNot("owner_hq", 10L)).thenReturn(false);

        UserDtos.UserCredentialsUpdateRequest req = new UserDtos.UserCredentialsUpdateRequest();
        req.setUsername("owner_hq");
        req.setNewPassword("NewPass99!");
        req.setReason("Requested by client");

        UserDtos.UserResponse res = userService.updateCredentials(10L, req, "127.0.0.1");
        assertEquals("owner_hq", res.getUsername());
        assertTrue(passwordEncoder.matches("NewPass99!", owner.getPasswordHash()));
        assertEquals(1, owner.getTokenVersion());
        assertEquals(0, owner.getFailedLoginAttempts());
        assertNull(owner.getLockoutUntil());
    }

    @Test
    void ownerCanChangeSystemAdminAndCashierButNotSuperAdmin() {
        authenticateAs("owner@store.com", "OWNER");
        when(storeAccessService.hasAllStoresAccess()).thenReturn(true);

        User superAdmin = makeUser(1L, "superadmin@vendor.com", "superadmin", "Vendor1!", "SUPER_ADMIN");
        User sysAdmin = makeUser(2L, "admin@store.com", "sysadmin", "Admin123!", "SYSTEM_ADMIN");
        when(userRepository.findById(1L)).thenReturn(Optional.of(superAdmin));
        when(userRepository.findById(2L)).thenReturn(Optional.of(sysAdmin));
        when(userRepository.existsByUsernameIgnoreCaseAndIdNot("store_admin", 2L)).thenReturn(false);

        UserDtos.UserCredentialsUpdateRequest req = new UserDtos.UserCredentialsUpdateRequest();
        req.setUsername("store_admin");
        req.setNewPassword("ResetPass1!");

        // OWNER cannot touch SUPER_ADMIN
        assertThrows(AccessDeniedException.class, () -> userService.updateCredentials(1L, req, "127.0.0.1"));

        // OWNER CAN touch SYSTEM_ADMIN
        UserDtos.UserResponse updated = userService.updateCredentials(2L, req, "127.0.0.1");
        assertEquals("store_admin", updated.getUsername());
    }

    @Test
    void managerCanOnlyChangeStaffInOwnStoreAndNeverProtectedRoles() {
        authenticateAs("manager@store.com", "MANAGER");
        when(storeAccessService.hasAllStoresAccess()).thenReturn(false);
        when(storeAccessService.usableStoreIds()).thenReturn(Set.of(100L));
        when(userStoreRepository.findActiveUserIdsByStoreIds(Set.of(100L))).thenReturn(List.of(20L));

        User ownCashier = makeUser(20L, "c1@store.com", "cashier1", "Pass123", "CASHIER");
        User otherCashier = makeUser(21L, "c2@store.com", "cashier2", "Pass123", "CASHIER");
        User owner = makeUser(10L, "owner@store.com", "owner", "Pass123", "OWNER");
        when(userRepository.findById(20L)).thenReturn(Optional.of(ownCashier));
        when(userRepository.findById(21L)).thenReturn(Optional.of(otherCashier));
        when(userRepository.findById(10L)).thenReturn(Optional.of(owner));

        UserDtos.UserCredentialsUpdateRequest req = new UserDtos.UserCredentialsUpdateRequest();
        req.setNewPassword("NewCashier1!");

        // Own store cashier -> allowed
        userService.updateCredentials(20L, req, "127.0.0.1");
        assertTrue(passwordEncoder.matches("NewCashier1!", ownCashier.getPasswordHash()));

        // Other store cashier -> denied
        assertThrows(AccessDeniedException.class, () -> userService.updateCredentials(21L, req, "127.0.0.1"));

        // OWNER -> denied
        assertThrows(AccessDeniedException.class, () -> userService.updateCredentials(10L, req, "127.0.0.1"));
    }
}
