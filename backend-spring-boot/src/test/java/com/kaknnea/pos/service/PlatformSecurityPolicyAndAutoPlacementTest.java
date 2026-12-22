package com.kaknnea.pos.service;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.*;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.kaknnea.pos.domain.AuditLog;
import com.kaknnea.pos.domain.BusinessSettings;
import com.kaknnea.pos.domain.Device;
import com.kaknnea.pos.domain.Register;
import com.kaknnea.pos.domain.Role;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.domain.Shift;
import com.kaknnea.pos.dto.AuthDtos;
import com.kaknnea.pos.dto.ShiftDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.exception.CodedApiException;
import com.kaknnea.pos.repository.AuditLogRepository;
import com.kaknnea.pos.repository.BusinessSettingsRepository;
import com.kaknnea.pos.repository.DeviceRepository;
import com.kaknnea.pos.repository.LoginAuditRepository;
import com.kaknnea.pos.repository.PasswordResetTokenRepository;
import com.kaknnea.pos.repository.PermissionRepository;
import com.kaknnea.pos.repository.RegisterRepository;
import com.kaknnea.pos.repository.ShiftRepository;
import com.kaknnea.pos.repository.StoreRepository;
import com.kaknnea.pos.repository.UserRepository;
import com.kaknnea.pos.repository.UserStoreRepository;
import com.kaknnea.pos.security.DeviceSecretPolicy;
import com.kaknnea.pos.security.JwtUtil;
import com.kaknnea.pos.security.RoleConstants;
import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.time.ZoneOffset;
import java.util.List;
import java.util.Optional;
import java.util.concurrent.atomic.AtomicReference;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.Test;
import org.mockito.ArgumentCaptor;
import org.springframework.mock.web.MockHttpServletRequest;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.test.util.ReflectionTestUtils;
import org.springframework.web.context.request.RequestContextHolder;
import org.springframework.web.context.request.ServletRequestAttributes;
import org.springframework.transaction.support.TransactionSynchronization;
import org.springframework.transaction.support.TransactionSynchronizationManager;

/**
 * Unit tests for V221 Super Admin device-placement policy, cache TTL/afterCommit semantics,
 * PLATFORM-tier audit isolation, and multi-store flexible auto-placement scoping.
 */
class PlatformSecurityPolicyAndAutoPlacementTest {

    @AfterEach
    void tearDown() {
        SecurityContextHolder.clearContext();
        RequestContextHolder.resetRequestAttributes();
        if (TransactionSynchronizationManager.isSynchronizationActive()) {
            TransactionSynchronizationManager.clearSynchronization();
        }
    }

    @Test
    void nullColumnInheritsYamlDefault_preservingProductionStrictMode() {
        BusinessSettingsRepository repo = mock(BusinessSettingsRepository.class);
        BusinessSettings row = new BusinessSettings();
        row.setId(1L);
        row.setRequireDevicePlacement(null); // Fresh V221 migration state
        when(repo.findAll()).thenReturn(List.of(row));

        PlatformSecurityPolicyService prodService =
                new PlatformSecurityPolicyService(repo, null, null, true);
        assertTrue(prodService.isRequireDevicePlacement(),
                "NULL DB column in production (require-device-placement=true) must stay strict");
        assertEquals("DEFAULT_CONFIG", prodService.getPolicy().get("source"));

        PlatformSecurityPolicyService devService =
                new PlatformSecurityPolicyService(repo, null, null, false);
        assertFalse(devService.isRequireDevicePlacement(),
                "NULL DB column in dev (require-device-placement=false) must stay flexible");
    }

    @Test
    void cacheExpiresAfter30sTtl_andUpdatesOnlyAfterTransactionCommit() {
        BusinessSettingsRepository repo = mock(BusinessSettingsRepository.class);
        BusinessSettings row = new BusinessSettings();
        row.setId(1L);
        row.setRequireDevicePlacement(false);
        when(repo.findAll()).thenReturn(List.of(row));

        AtomicReference<Instant> now = new AtomicReference<>(Instant.parse("2026-12-14T08:00:00Z"));
        Clock mutableClock = new Clock() {
            @Override public ZoneOffset getZone() { return ZoneOffset.UTC; }
            @Override public Clock withZone(java.time.ZoneId zone) { return this; }
            @Override public Instant instant() { return now.get(); }
        };

        PlatformSecurityPolicyService service =
                new PlatformSecurityPolicyService(repo, null, null, false, mutableClock);

        // Prime cache with false
        assertFalse(service.isRequireDevicePlacement());
        verify(repo, times(1)).findAll();

        // Simulate a rolled-back transaction: cache must NOT flip to true before commit!
        TransactionSynchronizationManager.initSynchronization();
        service.setRequireDevicePlacement(true);
        assertFalse(service.isRequireDevicePlacement(),
                "Before commit (or on rollback), in-memory cache must not expose uncommitted value");
        List<TransactionSynchronization> syncs = TransactionSynchronizationManager.getSynchronizations();
        TransactionSynchronizationManager.clearSynchronization(); // Rollback: afterCommit never called

        // Restore DB row as if DB rolled back too
        row.setRequireDevicePlacement(false);
        assertFalse(service.isRequireDevicePlacement());

        // Now simulate a committed transaction: afterCommit flips the cache immediately
        TransactionSynchronizationManager.initSynchronization();
        service.setRequireDevicePlacement(true);
        for (TransactionSynchronization s : TransactionSynchronizationManager.getSynchronizations()) {
            s.afterCommit();
        }
        TransactionSynchronizationManager.clearSynchronization();
        assertTrue(service.isRequireDevicePlacement(), "After commit, cache must reflect true immediately");

        // Another server node changes DB back to false; after 30s TTL this node picks it up without restart
        row.setRequireDevicePlacement(false);
        now.set(now.get().plus(Duration.ofSeconds(10)));
        assertTrue(service.isRequireDevicePlacement(), "Within 30s TTL, cached value is served");

        now.set(now.get().plus(Duration.ofSeconds(25)));
        assertFalse(service.isRequireDevicePlacement(), "Past 30s TTL, fresh DB value is reloaded");
    }

    @Test
    void policyUpdateWritesPlatformScopeAuditLog_evenWhenActorHasMultipleRoles() {
        BusinessSettingsRepository settingsRepo = mock(BusinessSettingsRepository.class);
        BusinessSettings row = new BusinessSettings();
        row.setId(1L);
        row.setRequireDevicePlacement(null);
        when(settingsRepo.findAll()).thenReturn(List.of(row));

        AuditLogRepository auditRepo = mock(AuditLogRepository.class);
        AuditService auditService = new AuditService(auditRepo, new ObjectMapper());

        UserRepository userRepo = mock(UserRepository.class);
        User multiRoleVendor = new User();
        multiRoleVendor.setId(99L);
        multiRoleVendor.setEmail("vendor@kaknnea.local");
        Role ownerRole = new Role();
        ownerRole.setName(RoleConstants.OWNER);
        Role superAdminRole = new Role();
        superAdminRole.setName(RoleConstants.SUPER_ADMIN);
        // LinkedHashSet with OWNER first to prove SUPER_ADMIN is never shadowed by iteration order
        java.util.Set<Role> orderedRoles = new java.util.LinkedHashSet<>();
        orderedRoles.add(ownerRole);
        orderedRoles.add(superAdminRole);
        multiRoleVendor.setRoles(orderedRoles);
        when(userRepo.findByEmail("vendor@kaknnea.local")).thenReturn(Optional.of(multiRoleVendor));

        SecurityContextHolder.getContext().setAuthentication(
                new UsernamePasswordAuthenticationToken("vendor@kaknnea.local", "n/a",
                        List.of(new SimpleGrantedAuthority("ROLE_SUPER_ADMIN"))));

        PlatformSecurityPolicyService service =
                new PlatformSecurityPolicyService(settingsRepo, auditService, userRepo, true);
        service.setRequireDevicePlacement(false);

        ArgumentCaptor<AuditLog> captor = ArgumentCaptor.forClass(AuditLog.class);
        verify(auditRepo).save(captor.capture());
        AuditLog saved = captor.getValue();
        assertEquals(AuditService.SCOPE_PLATFORM, saved.getScope(),
                "Vendor policy toggle must always be isolated in PLATFORM audit tier");
        assertEquals(RoleConstants.SUPER_ADMIN, saved.getActorRole());
        assertNull(saved.getStoreId(), "Platform audit entry must not attach to a tenant store");
    }

    @Test
    void flexibleModePlacesMultiStoreManagerIntoAssignedStore_neverUnassignedStoreOne() {
        UserRepository users = mock(UserRepository.class);
        PasswordEncoder encoder = mock(PasswordEncoder.class);
        JwtUtil jwt = mock(JwtUtil.class);
        LoginAuditRepository loginAudits = mock(LoginAuditRepository.class);
        PasswordResetTokenRepository resetTokens = mock(PasswordResetTokenRepository.class);
        DeviceRepository devices = mock(DeviceRepository.class);
        PermissionRepository perms = mock(PermissionRepository.class);
        StoreRepository stores = mock(StoreRepository.class);
        UserStoreRepository userStores = mock(UserStoreRepository.class);
        PlatformSecurityPolicyService policy = mock(PlatformSecurityPolicyService.class);
        when(policy.isRequireDevicePlacement()).thenReturn(false); // Flexible mode

        Store s1 = new Store(); s1.setId(1L); s1.setName("Branch 1");
        Store s2 = new Store(); s2.setId(2L); s2.setName("Branch 2");
        Store s3 = new Store(); s3.setId(3L); s3.setName("Branch 3");
        when(stores.findAll()).thenReturn(List.of(s1, s2, s3));

        // Manager assigned ONLY to stores 2 and 3 (NOT store 1!)
        User mgr = new User();
        mgr.setId(42L);
        mgr.setEmail("mgr23@kaknnea.local");
        mgr.setUsername("mgr23");
        mgr.setPasswordHash("hashed");
        mgr.setActive(true);
        Role mgrRole = new Role();
        mgrRole.setName("MANAGER");
        mgr.getRoles().add(mgrRole);

        when(users.findByUsernameIgnoreCase("mgr23")).thenReturn(Optional.of(mgr));
        when(encoder.matches("Pass123!", "hashed")).thenReturn(true);
        when(userStores.findActiveStoreIdsByUserId(42L)).thenReturn(List.of(2L, 3L));
        when(jwt.generateToken(any(), any(), any(), any(), anyInt())).thenReturn("jwt-tok");

        AtomicReference<Device> savedDevice = new AtomicReference<>();
        when(devices.findByTerminalId("POS-NEW-MGR23")).thenAnswer(inv -> Optional.ofNullable(savedDevice.get()));
        when(devices.save(any(Device.class))).thenAnswer(inv -> {
            Device d = inv.getArgument(0);
            savedDevice.set(d);
            return d;
        });

        AuthService authService = new AuthService(users, encoder, jwt, loginAudits, resetTokens, devices, perms);
        ReflectionTestUtils.setField(authService, "storeRepository", stores);
        ReflectionTestUtils.setField(authService, "userStoreRepository", userStores);
        ReflectionTestUtils.setField(authService, "platformSecurityPolicyService", policy);

        AuthDtos.LoginRequest req = new AuthDtos.LoginRequest();
        req.setEmail("mgr23");
        req.setPassword("Pass123!");
        req.setTerminalId("POS-NEW-MGR23");

        // First login: must place into Store 2 (one of manager's own stores), NEVER Store 1!
        authService.login(req, "127.0.0.1", "JUnit");
        assertNotNull(savedDevice.get());
        assertNotNull(savedDevice.get().getStore(), "Flexible mode must auto-place multi-store manager into one of their stores");
        assertEquals(2L, savedDevice.get().getStore().getId(),
                "Device must be placed in Store 2 (assigned), never Store 1 (unassigned)");

        // Second login on the same tablet MUST succeed (no DEVICE_STORE_MISMATCH self-lockout!)
        assertDoesNotThrow(() -> authService.login(req, "127.0.0.1", "JUnit"));
    }

    @Test
    void flexibleModeLeavesZeroStoreStaffAndMultiStoreGlobalOwnerUnplaced_whileSingleStorePlacesOwner() {
        UserRepository users = mock(UserRepository.class);
        PasswordEncoder encoder = mock(PasswordEncoder.class);
        JwtUtil jwt = mock(JwtUtil.class);
        LoginAuditRepository loginAudits = mock(LoginAuditRepository.class);
        PasswordResetTokenRepository resetTokens = mock(PasswordResetTokenRepository.class);
        DeviceRepository devices = mock(DeviceRepository.class);
        PermissionRepository perms = mock(PermissionRepository.class);
        StoreRepository stores = mock(StoreRepository.class);
        UserStoreRepository userStores = mock(UserStoreRepository.class);
        PlatformSecurityPolicyService policy = mock(PlatformSecurityPolicyService.class);
        when(policy.isRequireDevicePlacement()).thenReturn(false);

        Store s1 = new Store(); s1.setId(1L); s1.setName("Branch 1");
        Store s2 = new Store(); s2.setId(2L); s2.setName("Branch 2");
        when(stores.findAll()).thenReturn(List.of(s2, s1));
        when(jwt.generateToken(any(), any(), any(), any(), anyInt())).thenReturn("jwt-tok");
        when(encoder.matches(any(), any())).thenReturn(true);

        // 1) Cashier with 0 assigned stores -> must stay unplaced (null), NOT dumped into Store 1
        User unassignedCashier = new User();
        unassignedCashier.setId(50L);
        unassignedCashier.setEmail("c50@kaknnea.local");
        unassignedCashier.setUsername("c50");
        unassignedCashier.setPasswordHash("h");
        unassignedCashier.setActive(true);
        Role cashierRole = new Role(); cashierRole.setName("CASHIER");
        unassignedCashier.getRoles().add(cashierRole);
        when(users.findByUsernameIgnoreCase("c50")).thenReturn(Optional.of(unassignedCashier));
        when(userStores.findActiveStoreIdsByUserId(50L)).thenReturn(List.of());

        // 2) Global OWNER with 0 user_stores rows in multi-store setup -> must stay unplaced so StoreAccessService
        // never hard-locks the OWNER to Store 1 when switching stores in flexible mode.
        User owner = new User();
        owner.setId(1L);
        owner.setEmail("own@kaknnea.local");
        owner.setUsername("own");
        owner.setPasswordHash("h");
        owner.setActive(true);
        Role ownerRole = new Role(); ownerRole.setName("OWNER");
        owner.getRoles().add(ownerRole);
        when(users.findByUsernameIgnoreCase("own")).thenReturn(Optional.of(owner));
        when(userStores.findActiveStoreIdsByUserId(1L)).thenReturn(List.of());
        when(perms.findAll()).thenReturn(List.of());

        AtomicReference<Device> lastSaved = new AtomicReference<>();
        when(devices.findByTerminalId(any())).thenReturn(Optional.empty());
        when(devices.save(any(Device.class))).thenAnswer(inv -> {
            Device d = inv.getArgument(0);
            lastSaved.set(d);
            return d;
        });

        AuthService authService = new AuthService(users, encoder, jwt, loginAudits, resetTokens, devices, perms);
        ReflectionTestUtils.setField(authService, "storeRepository", stores);
        ReflectionTestUtils.setField(authService, "userStoreRepository", userStores);
        ReflectionTestUtils.setField(authService, "platformSecurityPolicyService", policy);

        AuthDtos.LoginRequest cReq = new AuthDtos.LoginRequest();
        cReq.setEmail("c50"); cReq.setPassword("p"); cReq.setTerminalId("POS-C50");
        authService.login(cReq, "127.0.0.1", "JUnit");
        assertNull(lastSaved.get().getStore(), "Non-global staff with 0 assigned stores must remain unplaced");

        AuthDtos.LoginRequest oReq = new AuthDtos.LoginRequest();
        oReq.setEmail("own"); oReq.setPassword("p"); oReq.setTerminalId("POS-OWN");
        authService.login(oReq, "127.0.0.1", "JUnit");
        assertNull(lastSaved.get().getStore(),
                "Multi-store Global OWNER must stay unplaced so store switching is never blocked by Store 1 lock");

        // 3) Single-store setup -> OWNER auto-places into that sole store
        when(stores.findAll()).thenReturn(List.of(s1));
        authService.login(oReq, "127.0.0.1", "JUnit");
        assertNotNull(lastSaved.get().getStore(), "Single-store setup should auto-place Global OWNER into sole store");
        assertEquals(1L, lastSaved.get().getStore().getId());
    }

    @Test
    void v222FlexiblePoliciesUpdateAtomically_andControlDeviceSecretPolicy() {
        BusinessSettingsRepository settingsRepo = mock(BusinessSettingsRepository.class);
        BusinessSettings row = new BusinessSettings();
        row.setId(1L);
        when(settingsRepo.findAll()).thenReturn(List.of(row));

        PlatformSecurityPolicyService policy = new PlatformSecurityPolicyService(
                settingsRepo, null, null, false, true, true, false);

        // Initial defaults preserved
        assertTrue(policy.isRequireDeviceRegisterBinding());
        assertTrue(policy.isShowPosDeviceControls());
        assertFalse(policy.isRequireDeviceSecret());

        // Easy Mode toggle disables binding & POS device controls
        policy.updatePolicies(java.util.Map.of(
                "requireDeviceRegisterBinding", false,
                "showPosDeviceControls", false,
                "requireDeviceSecret", true));
        assertFalse(policy.isRequireDeviceRegisterBinding());
        assertFalse(policy.isShowPosDeviceControls());
        assertTrue(policy.isRequireDeviceSecret());

        // DeviceSecretPolicy reflects live toggle immediately
        DeviceRepository deviceRepo = mock(DeviceRepository.class);
        when(deviceRepo.findByTerminalId("POS-NEW")).thenReturn(Optional.empty());
        DeviceSecretPolicy secretPolicy = new DeviceSecretPolicy(deviceRepo, false);
        ReflectionTestUtils.setField(secretPolicy, "securityPolicyService", policy);
        assertThrows(CodedApiException.class, () -> secretPolicy.checkLogin("POS-NEW", null));

        policy.updatePolicies(java.util.Map.of("requireDeviceSecret", false));
        assertDoesNotThrow(() -> secretPolicy.checkLogin("POS-NEW", null));
    }

    @Test
    void registerServiceAutoProvisionsMainThenPosN_whenStoreHasNoFreeRegister() {
        RegisterRepository regRepo = mock(RegisterRepository.class);
        StoreRepository storeRepo = mock(StoreRepository.class);
        ShiftRepository shiftRepo = mock(ShiftRepository.class);
        RegisterService service = new RegisterService(regRepo, storeRepo, shiftRepo);

        Store store = new Store();
        store.setId(5L);
        store.setName("Easy Cafe");

        // 1) Store has 0 registers -> provisions MAIN
        when(regRepo.findByStoreIdAndActiveTrueOrderByCodeAsc(5L)).thenReturn(List.of());
        when(regRepo.findByStoreIdAndCodeIgnoreCase(5L, "MAIN")).thenReturn(Optional.empty());
        when(regRepo.saveAndFlush(any(Register.class))).thenAnswer(inv -> inv.getArgument(0));
        Register first = service.resolveOrProvisionDefaultForOpen(store);
        assertEquals("MAIN", first.getCode());
        assertEquals("Main Counter", first.getName());

        // 2) Store has MAIN already in use -> provisions POS-2
        Register existingMain = new Register();
        existingMain.setId(10L);
        existingMain.setStore(store);
        existingMain.setCode("MAIN");
        existingMain.setActive(true);
        when(regRepo.findByStoreIdAndActiveTrueOrderByCodeAsc(5L)).thenReturn(List.of(existingMain));
        when(regRepo.findByStoreIdAndCodeIgnoreCase(5L, "MAIN")).thenReturn(Optional.of(existingMain));
        when(regRepo.findByStoreIdAndCodeIgnoreCase(5L, "POS-2")).thenReturn(Optional.empty());
        when(shiftRepo.findByRegisterIdAndStatusIn(eq(10L), any())).thenReturn(List.of(new Shift()));
        Register second = service.resolveOrProvisionDefaultForOpen(store);
        assertEquals("POS-2", second.getCode());
    }

    @Test
    void shiftServiceBlocksSecondShiftInEasyMode_whenPendingApprovalExists() {
        ShiftRepository shiftRepo = mock(ShiftRepository.class);
        UserRepository userRepo = mock(UserRepository.class);
        StoreRepository storeRepo = mock(StoreRepository.class);
        RegisterService regService = mock(RegisterService.class);
        com.kaknnea.pos.security.StoreAccessService storeAccess = mock(com.kaknnea.pos.security.StoreAccessService.class);
        PlatformSecurityPolicyService policy = mock(PlatformSecurityPolicyService.class);
        when(policy.isRequireDeviceRegisterBinding()).thenReturn(false);

        Store s1 = new Store(); s1.setId(1L); s1.setName("Main Store");
        User cashier = new User(); cashier.setId(7L); cashier.setEmail("c7@kaknnea.local");
        when(userRepo.findByEmail("c7@kaknnea.local")).thenReturn(Optional.of(cashier));
        when(storeRepo.findById(1L)).thenReturn(Optional.of(s1));
        when(storeAccess.requireStoreAccess(1L)).thenReturn(s1);

        Register r1 = new Register(); r1.setId(11L); r1.setCode("MAIN"); r1.setStore(s1);
        Shift pending = new Shift(); pending.setId(99L); pending.setStatus("PENDING_APPROVAL");
        pending.setStore(s1); pending.setRegister(r1); pending.setOpenedBy(cashier);

        when(shiftRepo.findByOpenedByIdAndStatus(7L, "OPEN")).thenReturn(List.of());
        when(shiftRepo.findByOpenedByIdAndStatus(7L, "PENDING_APPROVAL")).thenReturn(List.of(pending));

        SecurityContextHolder.getContext().setAuthentication(
                new UsernamePasswordAuthenticationToken("c7@kaknnea.local", "x", List.of()));
        RequestContextHolder.setRequestAttributes(new ServletRequestAttributes(new MockHttpServletRequest()));

        ShiftService shiftService = new ShiftService(
                shiftRepo, userRepo, storeRepo, null, null, null, null, null,
                regService, null, null, storeAccess, null, null);
        ReflectionTestUtils.setField(shiftService, "platformSecurityPolicyService", policy);

        ShiftDtos.OpenShiftRequest req = new ShiftDtos.OpenShiftRequest();
        req.setStoreId(1L);
        ApiException ex = assertThrows(ApiException.class, () -> shiftService.open(req));
        assertTrue(ex.getMessage().contains("waiting for manager approval"));
        verify(regService, never()).resolveOrProvisionDefaultForOpen(any());
        RequestContextHolder.resetRequestAttributes();
    }

    @Test
    void shiftServiceEasyModeFallsBackToAutoProvision_whenStaleBoundRegisterIsInactive() {
        ShiftRepository shiftRepo = mock(ShiftRepository.class);
        UserRepository userRepo = mock(UserRepository.class);
        StoreRepository storeRepo = mock(StoreRepository.class);
        RegisterService regService = mock(RegisterService.class);
        CashEventService cashEventService = mock(CashEventService.class);
        ShiftCashService shiftCashService = mock(ShiftCashService.class);
        when(shiftCashService.breakdown(any())).thenReturn(mock(ShiftCashService.Breakdown.class));
        com.kaknnea.pos.security.StoreAccessService storeAccess = mock(com.kaknnea.pos.security.StoreAccessService.class);
        PlatformSecurityPolicyService policy = mock(PlatformSecurityPolicyService.class);
        when(policy.isRequireDeviceRegisterBinding()).thenReturn(false);

        Store s1 = new Store(); s1.setId(1L); s1.setName("Main Store");
        User cashier = new User(); cashier.setId(7L); cashier.setEmail("c7@kaknnea.local");
        when(userRepo.findByEmail("c7@kaknnea.local")).thenReturn(Optional.of(cashier));
        when(storeRepo.findById(1L)).thenReturn(Optional.of(s1));
        when(storeAccess.requireStoreAccess(1L)).thenReturn(s1);

        Register fallback = new Register(); fallback.setId(12L); fallback.setCode("MAIN"); fallback.setStore(s1); fallback.setActive(true);
        when(regService.resolveForOpen(s1, 99L)).thenThrow(new ApiException("This register is inactive"));
        when(regService.resolveOrProvisionDefaultForOpen(s1)).thenReturn(fallback);
        when(shiftRepo.findByOpenedByIdAndStatus(7L, "OPEN")).thenReturn(List.of());
        when(shiftRepo.findByOpenedByIdAndStatus(7L, "PENDING_APPROVAL")).thenReturn(List.of());
        when(shiftRepo.findByRegisterIdAndStatusIn(12L, ShiftResolver.ACTIVE_STATUSES)).thenReturn(List.of());
        when(shiftRepo.saveAndFlush(any(Shift.class))).thenAnswer(inv -> {
            Shift s = inv.getArgument(0);
            s.setId(500L);
            return s;
        });

        SecurityContextHolder.getContext().setAuthentication(
                new UsernamePasswordAuthenticationToken("c7@kaknnea.local", "x", List.of()));
        MockHttpServletRequest httpReq = new MockHttpServletRequest();
        httpReq.setAttribute(com.kaknnea.pos.security.DeviceContextFilter.BOUND_REGISTER_ATTRIBUTE, 99L);
        RequestContextHolder.setRequestAttributes(new ServletRequestAttributes(httpReq));

        ShiftService shiftService = new ShiftService(
                shiftRepo, userRepo, storeRepo, null, mock(com.kaknnea.pos.repository.SaleRepository.class), null,
                cashEventService, null, regService, shiftCashService, null, storeAccess, null, null);
        ReflectionTestUtils.setField(shiftService, "platformSecurityPolicyService", policy);

        ShiftDtos.OpenShiftRequest req = new ShiftDtos.OpenShiftRequest();
        req.setStoreId(1L);
        req.setOpeningCash(java.math.BigDecimal.TEN);
        var out = shiftService.open(req);
        assertEquals("MAIN", out.getRegisterCode());
        verify(regService).resolveOrProvisionDefaultForOpen(s1);
        RequestContextHolder.resetRequestAttributes();
        SecurityContextHolder.clearContext();
    }

    @Test
    void shiftServiceFindActiveShiftDisambiguatesByStoreIdParam_whenUnboundMultiStore() {
        ShiftRepository shiftRepo = mock(ShiftRepository.class);
        com.kaknnea.pos.security.StoreAccessService storeAccess = mock(com.kaknnea.pos.security.StoreAccessService.class);
        when(storeAccess.canUseStore(2L)).thenReturn(true);

        Store s1 = new Store(); s1.setId(1L);
        Store s2 = new Store(); s2.setId(2L);
        User owner = new User(); owner.setId(1L);
        Shift shift1 = new Shift(); shift1.setId(101L); shift1.setStatus("OPEN"); shift1.setStore(s1); shift1.setOpenedBy(owner);
        Shift shift2 = new Shift(); shift2.setId(102L); shift2.setStatus("OPEN"); shift2.setStore(s2); shift2.setOpenedBy(owner);
        when(shiftRepo.findByOpenedByIdAndStatus(1L, "OPEN")).thenReturn(List.of(shift1, shift2));

        MockHttpServletRequest req = new MockHttpServletRequest();
        req.setParameter("storeId", "2");
        RequestContextHolder.setRequestAttributes(new ServletRequestAttributes(req));

        ShiftService shiftService = new ShiftService(
                shiftRepo, null, null, null, null, null, null, null,
                null, null, null, storeAccess, null, null);

        Shift found = shiftService.findActiveShift(owner);
        assertNotNull(found);
        assertEquals(102L, found.getId());
        RequestContextHolder.resetRequestAttributes();
    }

    @Test
    void shiftResolverThrowsLockedMessage_whenExpectedStoreHasPendingApprovalShift() {
        ShiftRepository shiftRepo = mock(ShiftRepository.class);
        Store s1 = new Store(); s1.setId(1L);
        Store s2 = new Store(); s2.setId(2L);
        User cashier = new User(); cashier.setId(7L);

        Shift pendingInStore2 = new Shift();
        pendingInStore2.setId(88L);
        pendingInStore2.setStatus("PENDING_APPROVAL");
        pendingInStore2.setStore(s2);
        pendingInStore2.setOpenedBy(cashier);

        when(shiftRepo.findByOpenedByIdAndStatus(7L, "OPEN")).thenReturn(List.of());
        when(shiftRepo.findByOpenedByIdAndStatus(7L, "PENDING_APPROVAL")).thenReturn(List.of(pendingInStore2));
        RequestContextHolder.setRequestAttributes(new ServletRequestAttributes(new MockHttpServletRequest()));
        try {
            assertNull(ShiftResolver.resolveReceivingShift(shiftRepo, cashier, s1.getId(), true));
            ApiException ex = assertThrows(ApiException.class,
                    () -> ShiftResolver.resolveReceivingShift(shiftRepo, cashier, s2.getId(), true));
            assertTrue(ex.getMessage().contains("waiting for manager approval"));
        } finally {
            RequestContextHolder.resetRequestAttributes();
        }
    }
}
