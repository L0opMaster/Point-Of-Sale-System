package com.kaknnea.pos.controller;

import com.kaknnea.pos.domain.Device;
import com.kaknnea.pos.domain.Register;
import com.kaknnea.pos.repository.DeviceRepository;
import com.kaknnea.pos.repository.RegisterRepository;
import com.kaknnea.pos.repository.StoreRepository;
import java.util.HashMap;
import java.util.Map;
import java.util.UUID;

/**
 * Test support: a POS terminal bound to a register of a given store - the caller context the backend trusts for
 * store-scoped inventory (device -> register -> store). Send {@link #HEADER} with the returned terminal id.
 */
final class StoreTerminals {

    static final String HEADER = "X-Terminal-Id";

    private final DeviceRepository devices;
    private final RegisterRepository registers;
    private final StoreRepository stores;
    private final Map<Long, String> byStore = new HashMap<>();

    StoreTerminals(DeviceRepository devices, RegisterRepository registers, StoreRepository stores) {
        this.devices = devices;
        this.registers = registers;
        this.stores = stores;
    }

    /** The terminal id of a device bound to a (new) register of {@code storeId}; one per store per instance. */
    String forStore(long storeId) {
        return byStore.computeIfAbsent(storeId, id -> {
            Register r = new Register();
            r.setStore(stores.findById(id).orElseThrow());
            r.setCode("TT-" + UUID.randomUUID().toString().substring(0, 8));
            r.setName("Test terminal register");
            r = registers.saveAndFlush(r);
            return device(r);
        });
    }

    /** A known, active device with NO register: no trusted store. */
    String unbound() {
        return device(null);
    }

    /** A known, active device with NO register that top management put in a store - a waiter phone or a kitchen screen. */
    String assignedTo(long storeId) {
        Device d = new Device();
        d.setTerminalId("T-" + UUID.randomUUID().toString().substring(0, 10));
        d.setName("Assigned phone");
        d.setActive(true);
        d.setStore(stores.findById(storeId).orElseThrow());
        return devices.saveAndFlush(d).getTerminalId();
    }

    /** A device bound to a register that has been deactivated. */
    String boundToInactiveRegister(long storeId) {
        Register r = new Register();
        r.setStore(stores.findById(storeId).orElseThrow());
        r.setCode("TI-" + UUID.randomUUID().toString().substring(0, 8));
        r.setName("Inactive register");
        r.setActive(false);
        r = registers.saveAndFlush(r);
        return device(r);
    }

    private String device(Register register) {
        Device d = new Device();
        d.setTerminalId("T-" + UUID.randomUUID().toString().substring(0, 10));
        d.setName("Test terminal");
        d.setActive(true);
        d.setRegister(register);
        return devices.saveAndFlush(d).getTerminalId();
    }
}
