package com.kaknnea.pos.service;

import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.StoreType;
import com.kaknnea.pos.exception.FeatureDisabledException;

/**
 * Resolves the enabled POS / operational feature set for each {@link StoreType}.
 * Keeps one unified backend & frontend codebase while tailoring screens and workflows
 * for Restaurants, Cafes, and Minimarts.
 */
public final class StoreFeaturePolicy {

    private StoreFeaturePolicy() {
    }

    public record StoreFeatures(
            boolean diningTables,
            boolean kitchenDisplay,
            boolean waiterApp,
            boolean qrMenu,
            boolean modifiers,
            boolean waitingNumber,
            boolean openTickets,
            boolean barcodeFirst
    ) {
    }

    public static StoreFeatures forType(StoreType type) {
        StoreType effective = type == null ? StoreType.RESTAURANT : type;
        return switch (effective) {
            case RESTAURANT -> new StoreFeatures(
                    true,  // diningTables
                    true,  // kitchenDisplay
                    true,  // waiterApp
                    true,  // qrMenu
                    true,  // modifiers
                    false, // waitingNumber
                    true,  // openTickets
                    false  // barcodeFirst
            );
            case CAFE -> new StoreFeatures(
                    false, // diningTables
                    true,  // kitchenDisplay (bar/drink prep)
                    false, // waiterApp
                    true,  // qrMenu (counter self-order)
                    true,  // modifiers (ice/sugar/size/toppings)
                    true,  // waitingNumber (queue/cup number)
                    true,  // openTickets
                    false  // barcodeFirst
            );
            case MINIMART -> new StoreFeatures(
                    false, // diningTables
                    false, // kitchenDisplay
                    false, // waiterApp
                    false, // qrMenu
                    false, // modifiers
                    false, // waitingNumber
                    false, // openTickets
                    true   // barcodeFirst
            );
        };
    }

    /** Refuses dining-table mutations on stores whose {@link StoreType} does not enable dining tables (e.g., CAFE, MINIMART). */
    public static void requireDiningTables(Store store) {
        if (store == null) {
            return;
        }
        StoreType type = store.getStoreType() == null ? StoreType.RESTAURANT : store.getStoreType();
        if (!forType(type).diningTables()) {
            throw new FeatureDisabledException("Dining tables are not enabled for " + type + " stores.");
        }
    }
}
