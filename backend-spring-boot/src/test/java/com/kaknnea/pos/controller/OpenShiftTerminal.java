package com.kaknnea.pos.controller;

import com.kaknnea.pos.repository.DeviceRepository;
import com.kaknnea.pos.repository.RegisterRepository;
import com.kaknnea.pos.repository.StoreRepository;
import org.springframework.context.ApplicationContext;

/**
 * Test support (12.1.b): a shift is only opened from a POS device that is bound to a register, so a test that opens one sends
 * {@link StoreTerminals#HEADER} with the terminal of such a device. Creates the register and the bound device on first use.
 */
final class OpenShiftTerminal {

    private OpenShiftTerminal() {}

    private static StoreTerminals terminals(ApplicationContext ctx) {
        return new StoreTerminals(ctx.getBean(DeviceRepository.class), ctx.getBean(RegisterRepository.class), ctx.getBean(StoreRepository.class));
    }

    /** A terminal bound to a new register of {@code storeId}. */
    static String forStore(ApplicationContext ctx, long storeId) {
        return terminals(ctx).forStore(storeId);
    }

    /** A terminal bound to a new register of the database's only store (the stores the legacy single-store tests assumed). */
    static String forOnlyStore(ApplicationContext ctx) {
        return forStore(ctx, ctx.getBean(StoreRepository.class).findAll().get(0).getId());
    }
}
