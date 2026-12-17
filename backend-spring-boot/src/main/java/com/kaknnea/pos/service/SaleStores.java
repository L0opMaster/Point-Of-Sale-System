package com.kaknnea.pos.service;

import com.kaknnea.pos.domain.Sale;
import com.kaknnea.pos.domain.Store;

/**
 * Which store an open order belongs to, for the places that route or count by store (kitchen events and tickets, QR / waiter orders):
 * the sale's own store, else its table's, else its shift's (or that shift's register's). {@code null} when none is known.
 */
public final class SaleStores {

    private SaleStores() {}

    public static Store of(Sale sale) {
        if (sale == null) {
            return null;
        }
        if (sale.getStore() != null) {
            return sale.getStore();
        }
        if (sale.getTable() != null && sale.getTable().getStore() != null) {
            return sale.getTable().getStore();
        }
        if (sale.getShift() != null) {
            if (sale.getShift().getStore() != null) {
                return sale.getShift().getStore();
            }
            if (sale.getShift().getRegister() != null) {
                return sale.getShift().getRegister().getStore();
            }
        }
        return null;
    }

    public static Long idOf(Sale sale) {
        Store store = of(sale);
        return store == null ? null : store.getId();
    }
}
