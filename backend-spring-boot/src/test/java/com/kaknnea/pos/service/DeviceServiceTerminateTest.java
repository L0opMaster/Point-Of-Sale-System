package com.kaknnea.pos.service;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertSame;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyCollection;
import static org.mockito.ArgumentMatchers.anyLong;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.lenient;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import com.kaknnea.pos.domain.Device;
import com.kaknnea.pos.domain.Register;
import com.kaknnea.pos.domain.Shift;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.dto.DeviceDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.DeviceRepository;
import com.kaknnea.pos.repository.RegisterRepository;
import com.kaknnea.pos.repository.ShiftRepository;
import com.kaknnea.pos.repository.StoreRepository;
import com.kaknnea.pos.repository.UserRepository;
import com.kaknnea.pos.security.DeviceContextFilter;
import com.kaknnea.pos.security.StoreAccessService;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.ArgumentCaptor;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.mock.web.MockHttpServletRequest;
import org.springframework.security.access.AccessDeniedException;
import org.springframework.web.context.request.RequestContextHolder;
import org.springframework.web.context.request.ServletRequestAttributes;

/**
 * Terminating, reinstating and assigning a store to a device: the store rule, the device you are on, an open shift (never a reason to
 * keep a lost device signed in), what a terminated device remembers, top-management-only actions, idempotence and the audit trail.
 */
@ExtendWith(MockitoExtension.class)
class DeviceServiceTerminateTest {

    @Mock private DeviceRepository deviceRepository;
    @Mock private RegisterRepository registerRepository;
    @Mock private ShiftRepository shiftRepository;
    @Mock private UserRepository userRepository;
    @Mock private AuditService auditService;
    @Mock private StoreAccessService storeAccessService;
    @Mock private StoreRepository storeRepository;

    private DeviceService service;

    @BeforeEach
    void setUp() {
        service = new DeviceService(deviceRepository, registerRepository, shiftRepository, userRepository, auditService,
                storeAccessService, storeRepository);
        lenient().when(userRepository.findByEmail(any())).thenReturn(Optional.empty());
        lenient().when(shiftRepository.findByRegisterIdAndStatusIn(anyLong(), anyCollection())).thenReturn(List.of());
        lenient().when(deviceRepository.saveAndFlush(any(Device.class))).thenAnswer(i -> i.getArgument(0));
    }

    @AfterEach
    void clearRequest() {
        RequestContextHolder.resetRequestAttributes();
    }

    private Store store(long id, String name) {
        Store store = new Store();
        store.setId(id);
        store.setName(name);
        return store;
    }

    private Register register(long id, long storeId) {
        Register r = new Register();
        r.setId(id);
        r.setStore(store(storeId, "Store " + storeId));
        r.setCode("POS-" + id);
        return r;
    }

    private Device device(long id, String terminalId, Register register) {
        Device d = new Device();
        d.setId(id);
        d.setTerminalId(terminalId);
        d.setRegister(register);
        return d;
    }

    private void signedInOn(String terminalId) {
        MockHttpServletRequest request = new MockHttpServletRequest();
        request.setAttribute(DeviceContextFilter.TERMINAL_ATTRIBUTE, terminalId);
        RequestContextHolder.setRequestAttributes(new ServletRequestAttributes(request));
    }

    // ── terminate ───────────────────────────────────────────────────────

    @Test
    void revokesTheDevice_freesItsRegister_remembersItsStore_andAudits() {
        Register r = register(2, 1);
        Device d = device(10, "POS-old", r);
        when(deviceRepository.findById(10L)).thenReturn(Optional.of(d));
        when(storeAccessService.hasAllStoresAccess()).thenReturn(false);
        when(storeAccessService.canUseStore(1L)).thenReturn(true);

        DeviceDtos.DeviceResponse out = service.terminate(10L);

        assertFalse(d.isActive());
        assertNull(d.getRegister());
        assertEquals(1L, d.getStore().getId(), "the branch that owned it keeps seeing it, terminated");
        assertEquals("TERMINATED", out.getStatus());
        assertEquals(1L, out.getStoreId());
        verify(auditService).log(any(), eq("DEVICE_TERMINATE"), eq("Device"), eq("10"), any(), any());
    }

    @Test
    void anOpenShiftDoesNotStopIt_theDeviceIsLockedOutAtOnce_andTheShiftIsRecordedForTheManager() {
        Register r = register(2, 1);
        Device d = device(10, "POS-stolen", r);
        Shift open = new Shift();
        open.setId(77L);
        when(deviceRepository.findById(10L)).thenReturn(Optional.of(d));
        when(storeAccessService.hasAllStoresAccess()).thenReturn(true);
        when(shiftRepository.findByRegisterIdAndStatusIn(eq(2L), anyCollection())).thenReturn(List.of(open));

        DeviceDtos.DeviceResponse out = service.terminate(10L);

        assertFalse(d.isActive());
        assertNull(d.getRegister());
        assertEquals("TERMINATED", out.getStatus());
        // the shift itself is left alone: nothing in the service touches it, a manager reconciles it later
        verify(shiftRepository, never()).save(any());
        ArgumentCaptor<Object> after = ArgumentCaptor.forClass(Object.class);
        verify(auditService).log(any(), eq("DEVICE_TERMINATE"), eq("Device"), eq("10"), any(), after.capture());
        assertEquals(List.of(77L), ((Map<?, ?>) after.getValue()).get("openShiftIds"));
    }

    @Test
    void theDeviceTheCallerIsSignedInOnCannotBeTerminated() {
        Device d = device(10, "POS-mine", register(2, 1));
        when(deviceRepository.findById(10L)).thenReturn(Optional.of(d));
        when(storeAccessService.hasAllStoresAccess()).thenReturn(true);
        signedInOn("POS-mine");

        assertThrows(ApiException.class, () -> service.terminate(10L));

        assertTrue(d.isActive());
        verify(deviceRepository, never()).saveAndFlush(any());
    }

    @Test
    void anotherStoresDeviceAndOneOfNoStoreAreRefusedToABranchManager() {
        Device other = device(11, "POS-branch", register(3, 2));
        Device noStore = device(12, "WAITER-x", null);
        when(deviceRepository.findById(11L)).thenReturn(Optional.of(other));
        when(deviceRepository.findById(12L)).thenReturn(Optional.of(noStore));
        when(storeAccessService.hasAllStoresAccess()).thenReturn(false);
        when(storeAccessService.canUseStore(2L)).thenReturn(false);

        assertThrows(AccessDeniedException.class, () -> service.terminate(11L));
        assertThrows(AccessDeniedException.class, () -> service.terminate(12L));

        assertTrue(other.isActive());
        assertTrue(noStore.isActive());
        verify(deviceRepository, never()).saveAndFlush(any());
    }

    @Test
    void aWaiterPhoneAssignedToTheManagersStoreIsTheirsToTerminate() {
        Device phone = device(13, "WAITER-y", null);
        phone.setStore(store(1, "Store 1"));
        when(deviceRepository.findById(13L)).thenReturn(Optional.of(phone));
        when(storeAccessService.hasAllStoresAccess()).thenReturn(false);
        when(storeAccessService.canUseStore(1L)).thenReturn(true);

        assertEquals("TERMINATED", service.terminate(13L).getStatus());

        assertFalse(phone.isActive());
        assertEquals(1L, phone.getStore().getId());
    }

    @Test
    void anUnknownDeviceDoesNotLeakWhetherItExists() {
        when(deviceRepository.findById(99L)).thenReturn(Optional.empty());

        when(storeAccessService.hasAllStoresAccess()).thenReturn(false);
        assertThrows(AccessDeniedException.class, () -> service.terminate(99L));

        when(storeAccessService.hasAllStoresAccess()).thenReturn(true);
        assertThrows(ApiException.class, () -> service.terminate(99L));
    }

    @Test
    void terminatingAgainChangesNothing() {
        Device d = device(10, "POS-old", null);
        d.setActive(false);
        when(deviceRepository.findById(10L)).thenReturn(Optional.of(d));
        when(storeAccessService.hasAllStoresAccess()).thenReturn(true);

        assertEquals("TERMINATED", service.terminate(10L).getStatus());

        verify(deviceRepository, never()).saveAndFlush(any());
        verify(auditService, never()).log(any(), any(), any(), any(), any(), any());
    }

    // ── reinstate ───────────────────────────────────────────────────────

    @Test
    void topManagementReinstatesATerminatedDevice_boundToNoRegister_withItsStoreKept() {
        Device d = device(10, "POS-old", null);
        d.setActive(false);
        d.setStore(store(1, "Store 1"));
        when(deviceRepository.findById(10L)).thenReturn(Optional.of(d));
        when(storeAccessService.hasAllStoresAccess()).thenReturn(true);

        DeviceDtos.DeviceResponse out = service.reinstate(10L);

        assertTrue(d.isActive());
        assertNull(d.getRegister());
        assertEquals("ACTIVE", out.getStatus());
        assertEquals(1L, out.getStoreId());
        verify(auditService).log(any(), eq("DEVICE_REINSTATE"), eq("Device"), eq("10"), any(), any());
    }

    @Test
    void aBranchManagerCannotReinstate_evenTheirOwnStoresDevice() {
        when(storeAccessService.hasAllStoresAccess()).thenReturn(false);

        assertThrows(AccessDeniedException.class, () -> service.reinstate(10L));

        verify(deviceRepository, never()).findById(any());
        verify(deviceRepository, never()).saveAndFlush(any());
    }

    @Test
    void reinstatingAnActiveDeviceChangesNothing() {
        Device d = device(10, "POS-old", null);
        when(deviceRepository.findById(10L)).thenReturn(Optional.of(d));
        when(storeAccessService.hasAllStoresAccess()).thenReturn(true);

        assertEquals("ACTIVE", service.reinstate(10L).getStatus());

        verify(deviceRepository, never()).saveAndFlush(any());
        verify(auditService, never()).log(any(), any(), any(), any(), any(), any());
    }

    @Test
    void bindingARegisterClearsTheAssignedStore_fromThenOnTheRegistersStoreIsTheDevicesStore() {
        lenient().when(storeAccessService.hasAllStoresAccess()).thenReturn(true); // top management: this test is about the shift / store rules
        Register target = register(2, 1);
        target.setActive(true);
        Device phone = device(13, "POS-new", null);
        phone.setStore(store(5, "Store 5"));
        when(deviceRepository.findById(13L)).thenReturn(Optional.of(phone));
        when(registerRepository.findById(2L)).thenReturn(Optional.of(target));
        DeviceDtos.BindRegisterRequest request = new DeviceDtos.BindRegisterRequest();
        request.setRegisterId(2L);

        DeviceDtos.DeviceResponse out = service.bind(13L, request);

        assertNull(phone.getStore());
        assertSame(target, phone.getRegister());
        assertEquals(1L, out.getStoreId());
    }

    private DeviceDtos.BindRegisterRequest bindTo(long registerId) {
        DeviceDtos.BindRegisterRequest request = new DeviceDtos.BindRegisterRequest();
        request.setRegisterId(registerId);
        return request;
    }

    @Test
    void aRegisterWithAnActiveShiftCannotBeBoundTo_soAnOrphanedShiftCannotBeHijacked() {
        lenient().when(storeAccessService.hasAllStoresAccess()).thenReturn(true); // top management: this test is about the shift / store rules
        Register target = register(2, 1);
        target.setActive(true);
        Device replacement = device(14, "POS-new", null);
        when(deviceRepository.findById(14L)).thenReturn(Optional.of(replacement));
        when(registerRepository.findById(2L)).thenReturn(Optional.of(target));
        // the device that held it was terminated mid-shift: the shift is still open on the register
        when(shiftRepository.findByRegisterIdAndStatusIn(eq(2L), anyCollection())).thenReturn(List.of(new Shift()));

        ApiException e = assertThrows(ApiException.class, () -> service.bind(14L, bindTo(2)));

        assertTrue(e.getMessage().contains("active shift"), e.getMessage());
        assertNull(replacement.getRegister());
        verify(deviceRepository, never()).saveAndFlush(any());
    }

    @Test
    void aRegisterWhoseShiftIsClosedCanBeBoundTo() {
        lenient().when(storeAccessService.hasAllStoresAccess()).thenReturn(true); // top management: this test is about the shift / store rules
        Register target = register(2, 1);
        target.setActive(true);
        Device replacement = device(14, "POS-new", null);
        when(deviceRepository.findById(14L)).thenReturn(Optional.of(replacement));
        when(registerRepository.findById(2L)).thenReturn(Optional.of(target));

        service.bind(14L, bindTo(2));

        assertSame(target, replacement.getRegister());
    }

    @Test
    void aDeviceAlreadyOnItsRegisterIsNotBlockedByThatRegistersShift() {
        lenient().when(storeAccessService.hasAllStoresAccess()).thenReturn(true); // top management: this test is about the shift / store rules
        Register own = register(2, 1);
        own.setActive(true);
        Device d = device(10, "POS-front", own);
        when(deviceRepository.findById(10L)).thenReturn(Optional.of(d));
        when(registerRepository.findById(2L)).thenReturn(Optional.of(own));
        lenient().when(shiftRepository.findByRegisterIdAndStatusIn(eq(2L), anyCollection())).thenReturn(List.of(new Shift()));

        assertEquals(2L, service.bind(10L, bindTo(2)).getRegister().getId());

        verify(deviceRepository, never()).saveAndFlush(any());
    }

    // ── bind / unbind: the caller's store ───────────────────────────────

    /** A branch manager of exactly these stores: strict access to them, a 403 for any other. (doReturn / doThrow: re-stubbing with when() would call the earlier stub.) */
    private void managerOf(long... own) {
        when(storeAccessService.hasAllStoresAccess()).thenReturn(false);
        lenient().doThrow(new AccessDeniedException("Not authorized for this store")).when(storeAccessService).requireStoreAccess(anyLong());
        lenient().doReturn(false).when(storeAccessService).canUseStore(anyLong());
        for (long id : own) {
            lenient().doReturn(store(id, "Store " + id)).when(storeAccessService).requireStoreAccess(id);
            lenient().doReturn(true).when(storeAccessService).canUseStore(id);
        }
    }

    private Register activeRegister(long id, long storeId) {
        Register r = register(id, storeId);
        r.setActive(true);
        return r;
    }

    @Test
    void aBranchManagerCannotBindADeviceToAnotherBranchesRegister() {
        managerOf(1);
        Device newTablet = device(14, "POS-new", null);
        when(deviceRepository.findById(14L)).thenReturn(Optional.of(newTablet));
        when(registerRepository.findById(9L)).thenReturn(Optional.of(activeRegister(9, 2)));

        assertThrows(AccessDeniedException.class, () -> service.bind(14L, bindTo(9)));

        assertNull(newTablet.getRegister());
        verify(deviceRepository, never()).saveAndFlush(any());
    }

    @Test
    void aBranchManagerBindsANewDeviceToTheirOwnBranchesRegister() {
        managerOf(1);
        Register own = activeRegister(2, 1);
        Device newTablet = device(14, "POS-new", null);
        when(deviceRepository.findById(14L)).thenReturn(Optional.of(newTablet));
        when(registerRepository.findById(2L)).thenReturn(Optional.of(own));

        assertEquals(2L, service.bind(14L, bindTo(2)).getRegister().getId());

        assertSame(own, newTablet.getRegister());
    }

    @Test
    void aBranchManagerCannotTakeAnotherBranchesTerminal_evenWithAllowStoreChange() {
        managerOf(1);
        Register theirs = activeRegister(2, 1);
        Register elsewhere = register(9, 2);
        Device otherBranchsTerminal = device(15, "POS-b", elsewhere);
        Device assignedPhone = device(16, "WAITER-b", null);
        assignedPhone.setStore(store(2, "Store 2"));
        when(deviceRepository.findById(15L)).thenReturn(Optional.of(otherBranchsTerminal));
        when(deviceRepository.findById(16L)).thenReturn(Optional.of(assignedPhone));
        when(registerRepository.findById(2L)).thenReturn(Optional.of(theirs));
        DeviceDtos.BindRegisterRequest move = bindTo(2);
        move.setAllowStoreChange(true);

        assertThrows(AccessDeniedException.class, () -> service.bind(15L, move));
        assertThrows(AccessDeniedException.class, () -> service.bind(16L, move));

        assertSame(elsewhere, otherBranchsTerminal.getRegister());
        assertNull(assignedPhone.getRegister());
        verify(deviceRepository, never()).saveAndFlush(any());
    }

    @Test
    void unknownIdsAreAForbiddenToABranchManager_andNotFoundToTopManagement() {
        when(deviceRepository.findById(99L)).thenReturn(Optional.empty());
        managerOf(1);
        assertThrows(AccessDeniedException.class, () -> service.bind(99L, bindTo(2)));

        when(storeAccessService.hasAllStoresAccess()).thenReturn(true);
        assertThrows(ApiException.class, () -> service.bind(99L, bindTo(2)));
    }

    @Test
    void topManagementBindsAnyDeviceToAnyRegister_withoutAStoreCheck() {
        when(storeAccessService.hasAllStoresAccess()).thenReturn(true);
        Register anywhere = activeRegister(9, 2);
        Device terminalOfStore1 = device(15, "POS-a", register(3, 1));
        when(deviceRepository.findById(15L)).thenReturn(Optional.of(terminalOfStore1));
        when(registerRepository.findById(9L)).thenReturn(Optional.of(anywhere));
        DeviceDtos.BindRegisterRequest move = bindTo(9);
        move.setAllowStoreChange(true);

        service.bind(15L, move);

        assertSame(anywhere, terminalOfStore1.getRegister());
        verify(storeAccessService, never()).requireStoreAccess(anyLong());
    }

    @Test
    void aBranchManagerUnbindsTheirOwnBranchesDevice_notAnotherBranchesNorAStorelessOne() {
        managerOf(1);
        Device own = device(10, "POS-a", register(2, 1));
        Device foreign = device(11, "POS-b", register(3, 2));
        Device storeless = device(12, "WAITER-x", null);
        when(deviceRepository.findById(10L)).thenReturn(Optional.of(own));
        when(deviceRepository.findById(11L)).thenReturn(Optional.of(foreign));
        when(deviceRepository.findById(12L)).thenReturn(Optional.of(storeless));

        assertNull(service.unbind(10L).getRegister());
        assertThrows(AccessDeniedException.class, () -> service.unbind(11L));
        assertThrows(AccessDeniedException.class, () -> service.unbind(12L));

        assertEquals(3L, foreign.getRegister().getId());
    }

    @Test
    void topManagementUnbindsAnyDevice() {
        when(storeAccessService.hasAllStoresAccess()).thenReturn(true);
        Device foreign = device(11, "POS-b", register(3, 2));
        when(deviceRepository.findById(11L)).thenReturn(Optional.of(foreign));

        assertNull(service.unbind(11L).getRegister());
    }

    // ── assign a store ──────────────────────────────────────────────────

    private DeviceDtos.AssignStoreRequest assign(long storeId) {
        DeviceDtos.AssignStoreRequest request = new DeviceDtos.AssignStoreRequest();
        request.setStoreId(storeId);
        return request;
    }

    @Test
    void topManagementPutsAWaiterPhoneInAStore_andItIsAudited() {
        Device phone = device(13, "WAITER-y", null);
        when(deviceRepository.findById(13L)).thenReturn(Optional.of(phone));
        when(storeRepository.findById(2L)).thenReturn(Optional.of(store(2, "Store 2")));
        when(storeAccessService.hasAllStoresAccess()).thenReturn(true);

        DeviceDtos.DeviceResponse out = service.assignStore(13L, assign(2));

        assertEquals(2L, phone.getStore().getId());
        assertEquals(2L, out.getStoreId());
        assertEquals("Store 2", out.getStoreName());
        verify(auditService).log(any(), eq("DEVICE_ASSIGN_STORE"), eq("Device"), eq("13"), any(), any());
    }

    @Test
    void aBranchManagerCannotAssignAStore() {
        when(storeAccessService.hasAllStoresAccess()).thenReturn(false);

        assertThrows(AccessDeniedException.class, () -> service.assignStore(13L, assign(2)));

        verify(deviceRepository, never()).saveAndFlush(any());
    }

    @Test
    void aDeviceThatHoldsARegisterIsInThatRegistersStore_soItCannotBeAssignedAnother() {
        Device pos = device(10, "POS-front", register(2, 1));
        when(deviceRepository.findById(10L)).thenReturn(Optional.of(pos));
        when(storeRepository.findById(2L)).thenReturn(Optional.of(store(2, "Store 2")));
        when(storeAccessService.hasAllStoresAccess()).thenReturn(true);

        assertThrows(ApiException.class, () -> service.assignStore(10L, assign(2)));

        assertNull(pos.getStore());
        verify(deviceRepository, never()).saveAndFlush(any());
    }

    @Test
    void anUnknownStoreIsRefused_andAssigningTheSameStoreAgainChangesNothing() {
        Device phone = device(13, "WAITER-y", null);
        phone.setStore(store(2, "Store 2"));
        when(deviceRepository.findById(13L)).thenReturn(Optional.of(phone));
        when(storeRepository.findById(2L)).thenReturn(Optional.of(store(2, "Store 2")));
        when(storeRepository.findById(404L)).thenReturn(Optional.empty());
        when(storeAccessService.hasAllStoresAccess()).thenReturn(true);

        assertThrows(ApiException.class, () -> service.assignStore(13L, assign(404)));
        assertEquals(2L, service.assignStore(13L, assign(2)).getStoreId());

        verify(deviceRepository, never()).saveAndFlush(any());
    }
}
