package com.kaknnea.pos.security;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyLong;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import com.kaknnea.pos.domain.Register;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.RegisterRepository;
import com.kaknnea.pos.repository.StoreRepository;
import com.kaknnea.pos.repository.UserRepository;
import com.kaknnea.pos.repository.UserStoreRepository;
import com.kaknnea.pos.service.PolicyGate;
import java.util.List;
import java.util.Optional;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.mock.web.MockHttpServletRequest;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.web.context.request.RequestContextHolder;
import org.springframework.web.context.request.ServletRequestAttributes;

/**
 * The one store-resolution order (sent -> bound device -> single permitted store -> the only store in the database -> 400 "choose a
 * store"), on the pure rule, with no Spring context. A one-store shop whose users have no membership yet keeps working; with two or
 * more stores nothing is ever guessed.
 */
class StoreResolutionOrderTest {

    private StoreRepository stores;
    private RegisterRepository registers;
    private UserRepository users;
    private UserStoreRepository memberships;
    private PolicyGate gate;
    private StoreAccessService access;
    private User user;

    private static Store store(long id) {
        Store s = new Store();
        s.setId(id);
        s.setName("Store " + id);
        return s;
    }

    @BeforeEach
    void setUp() {
        stores = mock(StoreRepository.class);
        registers = mock(RegisterRepository.class);
        users = mock(UserRepository.class);
        memberships = mock(UserStoreRepository.class);
        gate = mock(PolicyGate.class);
        access = new StoreAccessService(stores, registers, users, memberships, gate);
        user = new User();
        user.setId(7L);
        user.setEmail("u@test");
        user.setActive(true);
        when(users.findByEmail("u@test")).thenReturn(Optional.of(user));
        SecurityContextHolder.getContext().setAuthentication(
                new UsernamePasswordAuthenticationToken("u@test", "x", List.of(new SimpleGrantedAuthority("ROLE_CASHIER"))));
    }

    @AfterEach
    void tearDown() {
        SecurityContextHolder.clearContext();
        RequestContextHolder.resetRequestAttributes();
    }

    private void members(Long... ids) {
        when(memberships.findActiveStoreIdsByUserId(7L)).thenReturn(List.of(ids));
        for (Long id : ids) {
            when(memberships.existsByUserIdAndStoreIdAndActiveTrue(7L, id)).thenReturn(true);
        }
    }

    private void storesInDatabase(long... ids) {
        java.util.ArrayList<Store> all = new java.util.ArrayList<>();
        for (long id : ids) {
            all.add(store(id));
            when(stores.findById(id)).thenReturn(Optional.of(store(id)));
        }
        when(stores.findAll()).thenReturn(all);
    }

    @Test
    void aSentStoreComesFirst_andIsNotAFallback() {
        storesInDatabase(1, 2);
        members(2L);
        StoreAccessService.Resolution r = access.resolve(1L);
        assertEquals(1L, r.storeId());
        assertFalse(r.onlyStoreFallback());
    }

    @Test
    void aBoundDevicesStoreIsUsed() {
        storesInDatabase(1, 2);
        Register register = new Register();
        register.setId(5L);
        register.setStore(store(2));
        when(registers.findById(5L)).thenReturn(Optional.of(register));
        MockHttpServletRequest request = new MockHttpServletRequest();
        request.setAttribute(DeviceContextFilter.BOUND_REGISTER_ATTRIBUTE, 5L);
        RequestContextHolder.setRequestAttributes(new ServletRequestAttributes(request));
        StoreAccessService.Resolution r = access.resolve(null);
        assertEquals(2L, r.storeId());
        assertFalse(r.onlyStoreFallback());
    }

    /** A request from a device that holds no register but has a store assigned (what DeviceContextFilter records). */
    private void deviceAssignedTo(long storeId) {
        MockHttpServletRequest request = new MockHttpServletRequest();
        request.setAttribute(DeviceContextFilter.DEVICE_STORE_ATTRIBUTE, storeId);
        RequestContextHolder.setRequestAttributes(new ServletRequestAttributes(request));
    }

    @Test
    void aPhoneAssignedAStoreIsFixedToIt_membershipOfOtherStoresIsNotConsulted() {
        storesInDatabase(1, 2, 3);
        members(1L, 2L); // the waiter belongs to stores 1 and 2 ...
        deviceAssignedTo(2); // ... but this phone was put in store 2

        assertTrue(access.hasTrustedDevice());
        assertEquals(2L, access.trustedStoreId());
        assertEquals(java.util.Set.of(2L), access.permittedStoreIds());
        assertTrue(access.canUseStore(2L));
        assertFalse(access.canUseStore(1L), "locked to the phone's store, not to the waiter's memberships");
        assertEquals(2L, access.requireStoreAccess(2L).getId());
        assertThrows(org.springframework.security.access.AccessDeniedException.class, () -> access.requireStoreAccess(1L));
        // and when nothing is sent, the phone's store is the answer (the other memberships are never "several stores")
        StoreAccessService.Resolution r = access.resolve(null);
        assertEquals(2L, r.storeId());
        assertFalse(r.onlyStoreFallback());
    }

    @Test
    void aRegisterTakesPrecedenceOverAnAssignedStore() {
        storesInDatabase(1, 2);
        Register register = new Register();
        register.setId(5L);
        register.setStore(store(1));
        when(registers.findById(5L)).thenReturn(Optional.of(register));
        MockHttpServletRequest request = new MockHttpServletRequest();
        request.setAttribute(DeviceContextFilter.BOUND_REGISTER_ATTRIBUTE, 5L);
        request.setAttribute(DeviceContextFilter.DEVICE_STORE_ATTRIBUTE, 2L);
        RequestContextHolder.setRequestAttributes(new ServletRequestAttributes(request));

        assertEquals(1L, access.trustedStoreId());
        assertEquals(java.util.Set.of(1L), access.permittedStoreIds());
    }

    @Test
    void aDeviceWithNoStoreFixesNothing_membershipDecidesAsBefore() {
        storesInDatabase(1, 2);
        members(1L, 2L);
        RequestContextHolder.setRequestAttributes(new ServletRequestAttributes(new MockHttpServletRequest()));

        assertFalse(access.hasTrustedDevice());
        assertNull(access.trustedStoreId());
        assertEquals(java.util.Set.of(1L, 2L), access.permittedStoreIds());
        assertTrue(access.canUseStore(1L));
    }

    @Test
    void aSinglePermittedStoreIsUsed() {
        storesInDatabase(1, 2);
        members(2L);
        assertEquals(2L, access.resolve(null).storeId());
        verify(gate, never()).logNoticeDurably(any(), anyLong(), any());
    }

    @Test
    void severalPermittedStoresAreNeverGuessed() {
        storesInDatabase(1, 2, 3);
        members(1L, 2L);
        ApiException e = assertThrows(ApiException.class, () -> access.resolve(null));
        assertTrue(e.getMessage().contains("choose a store") && e.getMessage().contains("several stores"), e.getMessage());
    }

    @Test
    void theOnlyStoreInTheDatabaseIsUsedWhenTheUserHasNoMembership_andItIsLogged() {
        storesInDatabase(9);
        members();
        StoreAccessService.Resolution r = access.resolve(null);
        assertEquals(9L, r.storeId());
        assertTrue(r.onlyStoreFallback());
        verify(gate).logNoticeDurably(eq(PolicyGate.Rule.STORE_FALLBACK_ONLY_STORE), eq(9L), any());
        // and it needs no membership to be used
        assertEquals(9L, access.requireStoreAccessOrDefault(null).getId());
    }

    @Test
    void withTwoStoresAndNoMembership_itIs400_andNeitherStoreOneNorTheFirstIsPicked() {
        storesInDatabase(1, 2);
        members();
        ApiException e = assertThrows(ApiException.class, () -> access.resolve(null));
        assertTrue(e.getMessage().contains("choose a store") && e.getMessage().contains("no assigned store"), e.getMessage());
        verify(gate, never()).logNoticeDurably(any(), anyLong(), any());
    }

    @Test
    void withNoStoreAtAll_itIs400() {
        storesInDatabase();
        members();
        assertThrows(ApiException.class, () -> access.resolve(null));
    }

    @Test
    void usableStores_inAOneStoreDatabase_areTheOnlyStore_butNeverInAnother() {
        storesInDatabase(9);
        members();
        assertEquals(java.util.Set.of(9L), access.usableStoreIds());
        assertTrue(access.hasAllStoresAccess(), "everything the shop has, so reports are not narrowed (as before)");
        assertTrue(access.canUseStore(9L));

        storesInDatabase(1, 2);
        assertEquals(java.util.Set.of(), access.usableStoreIds());
        assertFalse(access.hasAllStoresAccess());
        assertFalse(access.canUseStore(1L));
    }

    @Test
    void aMemberOfEveryStoreSeesAll_aMemberOfSomeDoesNot() {
        storesInDatabase(1, 2);
        members(1L, 2L);
        assertTrue(access.hasAllStoresAccess());
        members(1L);
        assertFalse(access.hasAllStoresAccess());
        assertNull(null);
    }
}
