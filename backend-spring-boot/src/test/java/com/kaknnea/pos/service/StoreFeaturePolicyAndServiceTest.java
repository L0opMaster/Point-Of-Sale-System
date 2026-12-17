package com.kaknnea.pos.service;

import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.StoreType;
import com.kaknnea.pos.dto.StoreDtos;
import com.kaknnea.pos.repository.StoreRepository;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

import java.util.Optional;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.when;

@ExtendWith(MockitoExtension.class)
class StoreFeaturePolicyAndServiceTest {

    @Mock
    private StoreRepository storeRepository;

    @Test
    void restaurantEnablesDiningTablesWaiterQrAndModifiers() {
        var f = StoreFeaturePolicy.forType(StoreType.RESTAURANT);
        assertTrue(f.diningTables());
        assertTrue(f.kitchenDisplay());
        assertTrue(f.waiterApp());
        assertTrue(f.qrMenu());
        assertTrue(f.modifiers());
        assertTrue(f.openTickets());
        assertFalse(f.barcodeFirst());
    }

    @Test
    void cafeEnablesModifiersWaitingNumberAndDisablesDiningTablesAndWaiter() {
        var f = StoreFeaturePolicy.forType(StoreType.CAFE);
        assertFalse(f.diningTables());
        assertTrue(f.kitchenDisplay());
        assertFalse(f.waiterApp());
        assertTrue(f.qrMenu());
        assertTrue(f.modifiers());
        assertTrue(f.waitingNumber());
        assertTrue(f.openTickets());
        assertFalse(f.barcodeFirst());
    }

    @Test
    void minimartEnablesBarcodeFirstAndDisablesFoodServiceModules() {
        var f = StoreFeaturePolicy.forType(StoreType.MINIMART);
        assertFalse(f.diningTables());
        assertFalse(f.kitchenDisplay());
        assertFalse(f.waiterApp());
        assertFalse(f.qrMenu());
        assertFalse(f.modifiers());
        assertFalse(f.waitingNumber());
        assertFalse(f.openTickets());
        assertTrue(f.barcodeFirst());
    }

    @Test
    void parseStoreTypeHandlesCaseFallbackAndRejectsUnknownValues() {
        assertEquals(StoreType.CAFE, StoreType.fromStringOrDefault(" cafe ", StoreType.RESTAURANT));
        assertEquals(StoreType.MINIMART, StoreType.fromStringOrDefault("minimart", StoreType.RESTAURANT));
        assertEquals(StoreType.RESTAURANT, StoreType.fromStringOrDefault(null, StoreType.RESTAURANT));
        assertEquals(StoreType.CAFE, StoreType.fromStringOrDefault("  ", StoreType.CAFE));
        assertThrows(IllegalArgumentException.class,
                () -> StoreType.fromStringOrDefault("HOTEL", StoreType.RESTAURANT));
    }

    @Test
    void storeServiceCreateAndUpdatePersistsStoreTypeAndReturnsFeatures() {
        StoreService service = new StoreService(storeRepository);
        when(storeRepository.save(any(Store.class))).thenAnswer(inv -> {
            Store s = inv.getArgument(0);
            if (s.getId() == null) s.setId(10L);
            return s;
        });

        StoreDtos.StoreRequest createReq = new StoreDtos.StoreRequest();
        createReq.setName("Morning Brew");
        createReq.setStoreType("CAFE");

        StoreDtos.StoreResponse created = service.create(createReq);
        assertEquals(StoreType.CAFE, created.getStoreType());
        assertTrue(created.getFeatures().waitingNumber());
        assertFalse(created.getFeatures().diningTables());

        Store existing = new Store();
        existing.setId(10L);
        existing.setName("Morning Brew");
        existing.setStoreType(StoreType.CAFE);
        when(storeRepository.findById(10L)).thenReturn(Optional.of(existing));

        StoreDtos.StoreRequest updateReq = new StoreDtos.StoreRequest();
        updateReq.setName("Quick Mart");
        updateReq.setStoreType("MINIMART");

        StoreDtos.StoreResponse updated = service.update(10L, updateReq);
        assertEquals(StoreType.MINIMART, updated.getStoreType());
        assertTrue(updated.getFeatures().barcodeFirst());
        assertFalse(updated.getFeatures().modifiers());
    }

    @Test
    void storeServiceDefaultsToRestaurantWhenStoreTypeOmittedOnCreate() {
        StoreService service = new StoreService(storeRepository);
        when(storeRepository.save(any(Store.class))).thenAnswer(inv -> inv.getArgument(0));

        StoreDtos.StoreRequest req = new StoreDtos.StoreRequest();
        req.setName("Main Branch");

        StoreDtos.StoreResponse res = service.create(req);
        assertEquals(StoreType.RESTAURANT, res.getStoreType());
        assertTrue(res.getFeatures().diningTables());
    }

    @Test
    void requireDiningTablesBlocksMinimartAndCafeButAllowsRestaurant() {
        Store minimart = new Store();
        minimart.setStoreType(StoreType.MINIMART);
        assertThrows(com.kaknnea.pos.exception.FeatureDisabledException.class,
                () -> StoreFeaturePolicy.requireDiningTables(minimart));

        Store cafe = new Store();
        cafe.setStoreType(StoreType.CAFE);
        assertThrows(com.kaknnea.pos.exception.FeatureDisabledException.class,
                () -> StoreFeaturePolicy.requireDiningTables(cafe));

        Store restaurant = new Store();
        restaurant.setStoreType(StoreType.RESTAURANT);
        assertDoesNotThrow(() -> StoreFeaturePolicy.requireDiningTables(restaurant));
        assertDoesNotThrow(() -> StoreFeaturePolicy.requireDiningTables(null));
    }
}
