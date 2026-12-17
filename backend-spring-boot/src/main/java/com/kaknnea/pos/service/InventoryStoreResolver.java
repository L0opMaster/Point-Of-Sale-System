package com.kaknnea.pos.service;

import com.kaknnea.pos.domain.Sale;
import com.kaknnea.pos.domain.Shift;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.StoreRepository;
import java.util.List;

/**
 * The one rule for "which store does this sale's stock belong to", shared by every path that moves stock for a sale.
 * Stateless; no Spring dependencies of its own, so it can be used from any service without creating a bean cycle.
 *
 * <p>The answer is the store of the sale's shift (or, for a shift opened before shifts carried a store, of its register).
 * With no such source the only unambiguous answer is an installation with EXACTLY ONE configured store. With several
 * stores the caller is refused: a store is never picked because it happens to come first.
 */
final class InventoryStoreResolver {

    private InventoryStoreResolver() {}

    /**
     * @param pendingShift the shift that will own the sale if it has none yet (a QR/waiter order being paid), or null
     * @throws ApiException when no store, or more than one, could be the answer
     */
    static Store resolve(Sale sale, Shift pendingShift, StoreRepository storeRepository) {
        Shift shift = sale.getShift() != null ? sale.getShift() : pendingShift;
        if (shift != null) {
            if (shift.getStore() != null) {
                return shift.getStore();
            }
            if (shift.getRegister() != null && shift.getRegister().getStore() != null) {
                return shift.getRegister().getStore();
            }
        }
        List<Store> stores = storeRepository.findAll();
        if (stores.size() == 1) {
            return stores.get(0);
        }
        throw new ApiException(stores.isEmpty()
                ? "No store configured"
                : "Cannot determine which store this sale's stock belongs to; open the sale on a shift that has a store");
    }
}
