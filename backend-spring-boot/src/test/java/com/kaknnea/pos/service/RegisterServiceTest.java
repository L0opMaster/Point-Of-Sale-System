package com.kaknnea.pos.service;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertSame;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.verifyNoMoreInteractions;
import static org.mockito.Mockito.when;

import com.kaknnea.pos.domain.Register;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.exception.DeviceNotRegisteredException;
import com.kaknnea.pos.repository.RegisterRepository;
import com.kaknnea.pos.repository.ShiftRepository;
import com.kaknnea.pos.repository.StoreRepository;
import java.util.Optional;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

/**
 * 12.1.b: {@code resolveForOpen} guesses nothing. A request that names no register (a device that is not bound to one) is refused with
 * DEVICE_NOT_REGISTERED - a store's only register is not picked for it, and no "MAIN" register is created.
 */
class RegisterServiceTest {

    private RegisterRepository registers;
    private ShiftRepository shifts;
    private RegisterService service;
    private Store store;

    @BeforeEach
    void setUp() {
        registers = mock(RegisterRepository.class);
        shifts = mock(ShiftRepository.class);
        service = new RegisterService(registers, mock(StoreRepository.class), shifts);
        store = new Store();
        store.setId(1L);
    }

    private Register register(long id, Store of, boolean active) {
        Register r = new Register();
        r.setId(id);
        r.setStore(of);
        r.setCode("R" + id);
        r.setActive(active);
        return r;
    }

    @Test
    void noRegisterNamed_isRefusedWithDeviceNotRegistered_evenWhenTheStoreHasExactlyOneActiveRegister() {
        DeviceNotRegisteredException e = assertThrows(DeviceNotRegisteredException.class, () -> service.resolveForOpen(store, null));
        assertEquals("DEVICE_NOT_REGISTERED", DeviceNotRegisteredException.CODE);
        assertEquals(true, e instanceof ApiException, "still a 400 for older clients");
        // the store's registers are not even looked at: nothing is auto-picked, nothing is auto-created
        verifyNoInteractions(registers);
    }

    @Test
    void aStoreWithNoRegisterGetsNoMainRegister() {
        assertThrows(DeviceNotRegisteredException.class, () -> service.resolveForOpen(store, null));
        verifyNoInteractions(registers); // no save(...) of a "MAIN" register
    }

    @Test
    void aNamedActiveRegisterOfTheStoreIsUsed() {
        Register r = register(5, store, true);
        when(registers.findById(5L)).thenReturn(Optional.of(r));
        assertSame(r, service.resolveForOpen(store, 5L));
        verify(registers).findById(5L);
        verifyNoMoreInteractions(registers);
    }

    @Test
    void aNamedRegisterMustExistBeActiveAndBelongToTheStore() {
        Store other = new Store();
        other.setId(2L);
        when(registers.findById(6L)).thenReturn(Optional.of(register(6, store, false)));
        when(registers.findById(7L)).thenReturn(Optional.of(register(7, other, true)));
        when(registers.findById(8L)).thenReturn(Optional.empty());
        assertEquals("This register is inactive", assertThrows(ApiException.class, () -> service.resolveForOpen(store, 6L)).getMessage());
        assertEquals("This register belongs to a different store", assertThrows(ApiException.class, () -> service.resolveForOpen(store, 7L)).getMessage());
        assertEquals("Register not found", assertThrows(ApiException.class, () -> service.resolveForOpen(store, 8L)).getMessage());
    }

    @Test
    void deleteRefusesWhenShiftHistoryExists_andDeletesWhenUnused() {
        Register r = register(9, store, true);
        when(registers.findById(9L)).thenReturn(Optional.of(r));
        when(shifts.findByRegisterIdAndStatusIn(9L, ShiftResolver.ACTIVE_STATUSES)).thenReturn(java.util.List.of());
        when(shifts.existsByRegisterId(9L)).thenReturn(true);

        ApiException err = assertThrows(ApiException.class, () -> service.delete(9L));
        assertEquals("Register R9 has shift history and cannot be deleted; deactivate it instead", err.getMessage());

        when(shifts.existsByRegisterId(9L)).thenReturn(false);
        service.delete(9L);
        verify(registers).delete(r);
        verify(registers).flush();
    }
}
