package com.kaknnea.pos.service;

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
import com.kaknnea.pos.security.StoreAccessService;
import java.util.List;
import java.util.Optional;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.security.access.AccessDeniedException;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyCollection;
import static org.mockito.ArgumentMatchers.anyLong;
import static org.mockito.Mockito.*;

/** Force-unbind of one register / a whole store: store scope, active-shift guard, all-or-nothing, idempotence, audit. */
@ExtendWith(MockitoExtension.class)
class DeviceServiceForceUnbindTest {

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
    }

    private Register register(long id, long storeId, String code) {
        Store store = new Store();
        store.setId(storeId);
        Register r = new Register();
        r.setId(id);
        r.setStore(store);
        r.setCode(code);
        return r;
    }

    private Device device(long id, String terminalId, Register register) {
        Device d = new Device();
        d.setId(id);
        d.setTerminalId(terminalId);
        d.setRegister(register);
        return d;
    }

    @Test
    void freesTheRegisterAndAuditsIt() {
        Register r = register(2, 1, "POS-02");
        Device d = device(10, "POS-old", r);
        when(registerRepository.findById(2L)).thenReturn(Optional.of(r));
        when(storeAccessService.hasAllStoresAccess()).thenReturn(false);
        when(storeAccessService.canUseStore(1L)).thenReturn(true);
        when(deviceRepository.findByRegisterId(2L)).thenReturn(Optional.of(d));

        DeviceDtos.ForceUnbindResponse out = service.forceUnbindRegister(2L);

        assertNull(d.getRegister());
        assertEquals(1, out.getUnboundCount());
        assertEquals(List.of("POS-old"), out.getTerminalIds());
        verify(deviceRepository).saveAllAndFlush(List.of(d));
        verify(auditService).log(any(), eq("DEVICE_FORCE_UNBIND"), eq("Device"), eq("10"), any(), any());
    }

    @Test
    void aRegisterNobodyHoldsReleasesNothing() {
        Register r = register(2, 1, "POS-02");
        when(registerRepository.findById(2L)).thenReturn(Optional.of(r));
        when(storeAccessService.hasAllStoresAccess()).thenReturn(true);
        when(deviceRepository.findByRegisterId(2L)).thenReturn(Optional.empty());

        assertEquals(0, service.forceUnbindRegister(2L).getUnboundCount());
        verify(deviceRepository, never()).saveAllAndFlush(any());
        verifyNoInteractions(auditService);
    }

    @Test
    void anotherStoresRegisterIsRefusedBeforeAnythingChanges() {
        Register r = register(3, 2, "POS-03");
        Device d = device(11, "POS-branch", r);
        when(registerRepository.findById(3L)).thenReturn(Optional.of(r));
        when(storeAccessService.hasAllStoresAccess()).thenReturn(false);
        when(storeAccessService.canUseStore(2L)).thenReturn(false);

        assertThrows(AccessDeniedException.class, () -> service.forceUnbindRegister(3L));
        assertSame(r, d.getRegister());
        verify(deviceRepository, never()).saveAllAndFlush(any());
    }

    @Test
    void anUnknownRegisterIsForbiddenToAStoreScopedCallerAndNotFoundToAGlobalOne() {
        when(registerRepository.findById(99L)).thenReturn(Optional.empty());
        when(storeAccessService.hasAllStoresAccess()).thenReturn(false, true);

        assertThrows(AccessDeniedException.class, () -> service.forceUnbindRegister(99L));
        assertThrows(ApiException.class, () -> service.forceUnbindRegister(99L));
    }

    @Test
    void anActiveShiftBlocksTheForceUnbind() {
        Register r = register(2, 1, "POS-02");
        Device d = device(10, "POS-old", r);
        when(registerRepository.findById(2L)).thenReturn(Optional.of(r));
        when(storeAccessService.hasAllStoresAccess()).thenReturn(true);
        when(deviceRepository.findByRegisterId(2L)).thenReturn(Optional.of(d));
        when(shiftRepository.findByRegisterIdAndStatusIn(eq(2L), anyCollection())).thenReturn(List.of(new Shift()));

        ApiException e = assertThrows(ApiException.class, () -> service.forceUnbindRegister(2L));
        assertTrue(e.getMessage().contains("active shift"));
        assertSame(r, d.getRegister());
        verify(deviceRepository, never()).saveAllAndFlush(any());
    }

    @Test
    void unbindAllReleasesEveryDeviceOfTheStore() {
        Register a = register(1, 1, "POS-01");
        Register b = register(2, 1, "POS-02");
        Device d1 = device(10, "POS-a", a);
        Device d2 = device(11, "POS-b", b);
        when(storeAccessService.hasAllStoresAccess()).thenReturn(true);
        when(deviceRepository.findByRegisterStoreIdOrderByIdAsc(1L)).thenReturn(List.of(d1, d2));

        DeviceDtos.ForceUnbindResponse out = service.forceUnbindStore(1L);

        assertEquals(2, out.getUnboundCount());
        assertEquals(List.of("POS-a", "POS-b"), out.getTerminalIds());
        assertNull(d1.getRegister());
        assertNull(d2.getRegister());
        verify(auditService, times(2)).log(any(), eq("DEVICE_FORCE_UNBIND"), eq("Device"), any(), any(), any());
    }

    @Test
    void unbindAllIsAllOrNothingWhenOneRegisterHasAnActiveShift() {
        Register a = register(1, 1, "POS-01");
        Register b = register(2, 1, "POS-02");
        Device d1 = device(10, "POS-a", a);
        Device d2 = device(11, "POS-b", b);
        when(storeAccessService.hasAllStoresAccess()).thenReturn(true);
        when(deviceRepository.findByRegisterStoreIdOrderByIdAsc(1L)).thenReturn(List.of(d1, d2));
        when(shiftRepository.findByRegisterIdAndStatusIn(eq(2L), anyCollection())).thenReturn(List.of(new Shift()));

        assertThrows(ApiException.class, () -> service.forceUnbindStore(1L));
        assertSame(a, d1.getRegister());
        assertSame(b, d2.getRegister());
        verify(deviceRepository, never()).saveAllAndFlush(any());
    }

    @Test
    void unbindAllRefusesAStoreTheCallerMayNotUse() {
        when(storeAccessService.hasAllStoresAccess()).thenReturn(false);
        when(storeAccessService.canUseStore(2L)).thenReturn(false);

        assertThrows(AccessDeniedException.class, () -> service.forceUnbindStore(2L));
        verifyNoInteractions(deviceRepository);
    }
}
