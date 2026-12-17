package com.kaknnea.pos.security;

import static org.junit.jupiter.api.Assertions.assertDoesNotThrow;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import java.util.List;
import java.util.Set;
import org.junit.jupiter.api.Test;
import com.kaknnea.pos.exception.ActionForbiddenException;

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

    @Test
    void anEmptyRequestAlwaysPasses() {
        assertDoesNotThrow(() -> PermissionDelegationGuard.requireSubset(Set.of(), List.of()));
    }
}
