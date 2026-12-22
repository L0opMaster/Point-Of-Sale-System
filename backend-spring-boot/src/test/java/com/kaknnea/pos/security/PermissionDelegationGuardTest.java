package com.kaknnea.pos.security;

import static org.junit.jupiter.api.Assertions.assertDoesNotThrow;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

import com.kaknnea.pos.service.FeatureModuleService;
import java.util.List;
import java.util.Set;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.Test;
import com.kaknnea.pos.exception.ActionForbiddenException;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.test.util.ReflectionTestUtils;

/** The subset rule on its own (no database): a caller may hand out only what they hold. */
class PermissionDelegationGuardTest {

    @Test
    void subsetIsAllowed() {
        assertDoesNotThrow(() -> PermissionDelegationGuard.requireSubset(Set.of("POS_SALE", "VOID_SALE"), List.of("POS_SALE")));
    }

    @Test
    void permissionTheCallerLacksIsRefusedWithTheStandardMessage() {
        ActionForbiddenException e = assertThrows(ActionForbiddenException.class,
                () -> PermissionDelegationGuard.requireSubset(Set.of("POS_SALE"), List.of("POS_SALE", "POS_REFUND")));
        assertEquals("You cannot grant permissions you do not possess", e.getMessage());
    }

    @Test
    void thePermPrefixDoesNotMatter() {
        assertDoesNotThrow(() -> PermissionDelegationGuard.requireSubset(Set.of("PERM_POS_SALE"), List.of("POS_SALE")));
        assertDoesNotThrow(() -> PermissionDelegationGuard.requireSubset(Set.of("POS_SALE"), List.of("PERM_POS_SALE")));
    }

    @AfterEach
    void clearSecurity() {
        SecurityContextHolder.clearContext();
    }

    @Test
    void anEmptyRequestAlwaysPasses() {
        assertDoesNotThrow(() -> PermissionDelegationGuard.requireSubset(Set.of(), List.of()));
    }

    @Test
    void ownerCanGrantUnlockedTerminalPermissions_whenSelfServiceTerminalsIsOn_butNotLockedBranches() {
        AuthorityService authorityService = mock(AuthorityService.class);
        FeatureModuleService featureModules = mock(FeatureModuleService.class);
        when(authorityService.allPermissionNames()).thenReturn(Set.of(
                "POS_REGISTER_VIEW", "SHIFTS_REGISTERS_MANAGE", "SHIFTS_REGISTERS_BIND_DEVICE", "STORE_MANAGE"));
        when(featureModules.isPermissionAllowed(org.mockito.ArgumentMatchers.anyString())).thenReturn(true);
        when(featureModules.selfServicePermissions()).thenReturn(Set.of(
                "SHIFTS_REGISTERS_VIEW", "SHIFTS_REGISTERS_MANAGE", "SHIFTS_REGISTERS_BIND_DEVICE",
                "DEVICE_TERMINATE", "DEVICE_TERMINATE_ALL"));

        PermissionDelegationGuard guard = new PermissionDelegationGuard(authorityService);
        ReflectionTestUtils.setField(guard, "featureModuleService", featureModules);

        SecurityContextHolder.getContext().setAuthentication(
                new UsernamePasswordAuthenticationToken("owner@k", "x",
                        List.of(new SimpleGrantedAuthority("ROLE_OWNER"))));

        assertTrue(guard.grantable().contains("SHIFTS_REGISTERS_MANAGE"));
        assertFalse(guard.grantable().contains("STORE_MANAGE"));
        assertDoesNotThrow(() -> guard.requireMayGrant(List.of("SHIFTS_REGISTERS_MANAGE", "SHIFTS_REGISTERS_BIND_DEVICE")));
        assertThrows(ActionForbiddenException.class, () -> guard.requireMayGrant(List.of("STORE_MANAGE")));
    }
}
