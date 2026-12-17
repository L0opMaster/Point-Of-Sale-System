package com.kaknnea.pos.service;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.StoreRepository;
import com.kaknnea.pos.security.StoreAccessService;
import java.util.List;
import java.util.Optional;
import java.util.Set;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.security.access.AccessDeniedException;

/**
 * Single-store shops behave exactly as before (nothing is narrowed, nothing is refused, nothing needs a membership); with several
 * stores the report / list scope follows the caller's own stores and the AUDIT / ENFORCE setting.
 */
class StoreScopeGuardTest {

    private StoreAccessService access;
    private PolicyGate gate;
    private StoreRepository stores;
    private StoreScopeGuard guard;

    private static Store store(long id) {
        Store s = new Store();
        s.setId(id);
        return s;
    }

    @BeforeEach
    void setUp() {
        access = mock(StoreAccessService.class);
        gate = mock(PolicyGate.class);
        stores = mock(StoreRepository.class);
        guard = new StoreScopeGuard(access, gate, stores);
        when(access.onlyStoreId()).thenReturn(null); // (a mock would answer 0 for a Long)
        when(stores.findById(any())).thenAnswer(i -> Optional.of(store((Long) i.getArgument(0))));
    }

    private void oneStoreDatabase() {
        when(access.onlyStoreId()).thenReturn(9L);
        when(access.hasAllStoresAccess()).thenReturn(true);
        when(access.usableStoreIds()).thenReturn(Set.of(9L));
    }

    @Test
    void oneStoreDatabase_reportsAreNeverNarrowed_whateverIsSent() {
        oneStoreDatabase();
        assertNull(guard.resolveReportStore(null, "r"));
        assertNull(guard.resolveReportStore(9L, "r"), "an app that always sends the store changes nothing");
        verify(gate, never()).logViolationDurably(any(), any(), any(), any(), any());
    }

    @Test
    void oneStoreDatabase_listsAreNeverNarrowed_andKeepRowsWithNoStore() {
        oneStoreDatabase();
        StoreScopeGuard.ListScope scope = guard.listScope(9L, "receipt");
        assertNull(scope.restrictTo());
        assertTrue(scope.shows(null));
        assertTrue(scope.shows(9L));
        assertEquals(List.of(1, 2), guard.filterRows(guard.listScope(null, "receipt"), List.of(1, 2), r -> null));
    }

    @Test
    void oneStoreDatabase_aListFilteredToAnUnknownStore_is400() {
        oneStoreDatabase();
        when(stores.findById(5L)).thenReturn(Optional.empty());
        assertThrows(ApiException.class, () -> guard.listScope(5L, "receipt"));
    }

    @Test
    void severalStores_aCallerWithOneStoreGetsThatStoreByDefault() {
        when(access.hasAllStoresAccess()).thenReturn(false);
        when(access.usableStoreIds()).thenReturn(Set.of(2L));
        assertEquals(2L, guard.resolveReportStore(null, "r"));
    }

    @Test
    void severalStores_anOwnerOrAllStoresCallerGetsEverything_orWhatTheyPick() {
        when(access.hasAllStoresAccess()).thenReturn(true);
        assertNull(guard.resolveReportStore(null, "r"));
        assertEquals(3L, guard.resolveReportStore(3L, "r"));
        verify(gate, never()).logViolationDurably(any(), any(), any(), any(), any());
    }

    @Test
    void severalStores_aCallerWithSeveralStoresAndNoChoice_isLoggedInAudit_andToldToChooseInEnforce() {
        when(access.hasAllStoresAccess()).thenReturn(false);
        when(access.usableStoreIds()).thenReturn(Set.of(1L, 2L));
        when(gate.enforcing()).thenReturn(false);
        assertNull(guard.resolveReportStore(null, "r"));
        verify(gate).logViolationDurably(eq(PolicyGate.Rule.STORE_SCOPE_VIOLATION), any(), any(), any(), any());
        when(gate.enforcing()).thenReturn(true);
        ApiException e = assertThrows(ApiException.class, () -> guard.resolveReportStore(null, "r"));
        assertTrue(e.getMessage().contains("choose a store"));
    }

    @Test
    void severalStores_aCallerWithNoStoreAtAll_is403InEnforce() {
        when(access.hasAllStoresAccess()).thenReturn(false);
        when(access.usableStoreIds()).thenReturn(Set.of());
        when(gate.enforcing()).thenReturn(true);
        assertThrows(AccessDeniedException.class, () -> guard.resolveReportStore(null, "r"));
    }

    @Test
    void aStoreTheCallerMayNotUse_isLoggedInAudit_andRefusedDurablyInEnforce() {
        when(access.canUseStore(4L)).thenReturn(false);
        when(gate.enforces(PolicyGate.Rule.STORE_SCOPE_VIOLATION)).thenReturn(false);
        assertEquals(4L, guard.authorize(4L, "x").getId());
        verify(gate).logViolationDurably(eq(PolicyGate.Rule.STORE_SCOPE_VIOLATION), eq(4L), any(), any(), any());
        when(gate.enforces(PolicyGate.Rule.STORE_SCOPE_VIOLATION)).thenReturn(true);
        assertThrows(AccessDeniedException.class, () -> guard.authorize(4L, "x"));
    }

    @Test
    void aStoreTheCallerMayUse_needsNoLog() {
        when(access.canUseStore(4L)).thenReturn(true);
        assertFalse(guard.authorize(4L, "x") == null);
        verify(gate, never()).logViolationDurably(any(), any(), any(), any(), any());
    }

    // ── a list asked for one store (the receipts list behind the owner's store switcher) ──

    @Test
    void severalStores_anAllStoresCallerOnADeviceBoundToAnotherStore_getsTheStoreTheyAsked() {
        // The device is bound to store 2 (the caller's usable stores hold just that one), the owner asks for store 3.
        when(access.hasAllStoresAccess()).thenReturn(true);
        when(access.usableStoreIds()).thenReturn(Set.of(2L));

        StoreScopeGuard.ListScope scope = guard.listScope(3L, "receipt");

        assertTrue(scope.shows(3L), "the store asked for is shown");
        assertFalse(scope.shows(2L), "the device's own store does not leak into the answer");
        assertFalse(scope.shows(null), "a row with no store is not part of an explicit store");
        verify(gate, never()).logViolationDurably(any(), any(), any(), any(), any());
    }

    @Test
    void severalStores_anAllStoresCallerAskingForNoStore_seesEveryStore() {
        when(access.hasAllStoresAccess()).thenReturn(true);
        when(access.usableStoreIds()).thenReturn(Set.of(2L));

        StoreScopeGuard.ListScope scope = guard.listScope(null, "receipt");

        assertTrue(scope.shows(2L));
        assertTrue(scope.shows(3L));
    }

    @Test
    void severalStores_aCashierOnABoundDevice_cannotAskForAnotherStore() {
        when(access.hasAllStoresAccess()).thenReturn(false);
        when(access.usableStoreIds()).thenReturn(Set.of(2L));
        when(access.canUseStore(3L)).thenReturn(false);
        when(gate.enforces(PolicyGate.Rule.STORE_SCOPE_VIOLATION)).thenReturn(true);

        assertThrows(AccessDeniedException.class, () -> guard.listScope(3L, "receipt"));
    }

    @Test
    void severalStores_aCashierOnABoundDevice_isNarrowedToTheirStore_whenTheyAskForNone() {
        when(access.hasAllStoresAccess()).thenReturn(false);
        when(access.usableStoreIds()).thenReturn(Set.of(2L));
        when(gate.enforcing()).thenReturn(true);

        StoreScopeGuard.ListScope scope = guard.listScope(null, "receipt");

        assertTrue(scope.shows(2L));
        assertFalse(scope.shows(3L));
    }

    // ── held tickets ────────────────────────────────────────────────────

    @Test
    void oneStoreShop_aTicketWithNoStore_isWorkableByEveryone_andNothingIsHidden() {
        when(access.onlyStoreId()).thenReturn(9L);
        when(gate.enforcing()).thenReturn(true);
        guard.authorizeTicket(null, "held ticket 1"); // no exception, no log
        verify(gate, never()).logViolationDurably(any(), any(), any(), any(), any());
        assertEquals(List.of(1, 2), guard.hideUnassigned(List.of(1, 2), r -> null));
    }

    @Test
    void severalStores_aTicketWithNoStore_isForOwnersAndManagers() {
        when(gate.enforcing()).thenReturn(true);
        when(gate.callerAny(DiningPermissions.ASSIGN_STORE)).thenReturn(false);
        assertThrows(AccessDeniedException.class, () -> guard.authorizeTicket(null, "held ticket 1"));
        assertEquals(List.of(2), guard.hideUnassigned(List.of(1, 2), r -> r == 1 ? null : 5L));
        when(gate.callerAny(DiningPermissions.ASSIGN_STORE)).thenReturn(true);
        guard.authorizeTicket(null, "held ticket 1"); // a manager may
        assertEquals(List.of(1, 2), guard.hideUnassigned(List.of(1, 2), r -> null));
    }

    @Test
    void severalStores_inAudit_aTicketWithNoStoreIsAllowedAndLogged() {
        when(gate.enforcing()).thenReturn(false);
        when(gate.callerAny(DiningPermissions.ASSIGN_STORE)).thenReturn(false);
        guard.authorizeTicket(null, "held ticket 1");
        verify(gate).logViolationDurably(eq(PolicyGate.Rule.STORE_SCOPE_VIOLATION), any(), any(), any(), any());
        assertEquals(List.of(1, 2), guard.hideUnassigned(List.of(1, 2), r -> null), "AUDIT hides nothing");
    }

    @Test
    void aNewTicketTakesTheResolvedStore_orNone() {
        when(access.tryResolve(null)).thenReturn(new StoreAccessService.Resolution(4L, false));
        assertEquals(4L, guard.storeForNewTicket(null, "t").getId());
        when(access.tryResolve(null)).thenReturn(null);
        assertNull(guard.storeForNewTicket(null, "t"), "nothing is guessed: the ticket is held without a store");
    }
}
