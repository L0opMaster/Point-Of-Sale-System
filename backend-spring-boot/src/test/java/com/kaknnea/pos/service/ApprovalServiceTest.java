package com.kaknnea.pos.service;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.UserRepository;
import com.kaknnea.pos.security.AuthorityService;
import java.math.BigDecimal;
import java.util.List;
import java.util.Optional;
import java.util.Set;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.security.crypto.password.PasswordEncoder;

/** The APPROVER may hold ANY of an action's permissions: the new granular one or the legacy one. No database. */
class ApprovalServiceTest {

    private UserRepository users;
    private AuthorityService authorities;
    private JdbcTemplate jdbc;
    private ApprovalService approvals;

    @BeforeEach
    void setUp() {
        users = mock(UserRepository.class);
        authorities = mock(AuthorityService.class);
        jdbc = mock(JdbcTemplate.class);
        PasswordEncoder encoder = mock(PasswordEncoder.class);
        SecurityPolicyService policy = mock(SecurityPolicyService.class);
        when(policy.approvalTtlSeconds()).thenReturn(120);
        when(encoder.matches(anyString(), anyString())).thenReturn(true);
        approvals = new ApprovalService(jdbc, users, encoder, authorities, policy);
        user("till@k", 1L);
        SecurityContextHolder.getContext().setAuthentication(new UsernamePasswordAuthenticationToken("till@k", "x", List.of()));
    }

    @AfterEach
    void clear() {
        SecurityContextHolder.clearContext();
    }

    private User user(String email, long id) {
        User u = new User();
        u.setId(id);
        u.setEmail(email);
        u.setPasswordHash("hash");
        u.setActive(true);
        when(users.findByEmail(email)).thenReturn(Optional.of(u));
        return u;
    }

    /** An approver who holds exactly these permissions (as the database stores them, no PERM_ prefix). */
    private void approverHolding(String... permissions) {
        user("boss@k", 2L);
        when(authorities.snapshot("boss@k")).thenReturn(new AuthorityService.Snapshot(List.of(), Set.of(permissions)));
    }

    private ApprovalService.Issued approve(String action) {
        return approvals.issue(new ApprovalService.Request(action, 5L, new BigDecimal("10"), "boss@k", "pw", "checked"));
    }

    @Test
    void theApproverPermissionsPerActionAreNewThenLegacy() {
        assertEquals(List.of("POS_RECEIPTS_VOID", "VOID_SALE"), ApprovalService.REQUIRED_PERMISSION.get("VOID_SALE"));
        assertEquals(List.of("POS_RECEIPTS_RESTORE", "VOID_SALE"), ApprovalService.REQUIRED_PERMISSION.get("RESTORE_SALE"));
        assertEquals(List.of("POS_RECEIPTS_REFUND_APPROVE", "POS_REFUND"), ApprovalService.REQUIRED_PERMISSION.get("POS_REFUND"));
        assertEquals(List.of("POS_REGISTER_DISCOUNT_OVER_LIMIT", "DISCOUNT_OVER_LIMIT"), ApprovalService.REQUIRED_PERMISSION.get("DISCOUNT_OVER_LIMIT"));
        assertEquals(List.of("POS_REGISTER_PRICE_OVERRIDE", "PRICE_OVERRIDE"), ApprovalService.REQUIRED_PERMISSION.get("PRICE_OVERRIDE"));
        assertEquals(List.of("SHIFTS_CASH_OUT_OVER_LIMIT"), ApprovalService.REQUIRED_PERMISSION.get("CASH_EVENT_OVERLIMIT"));
        assertEquals(6, ApprovalService.REQUIRED_PERMISSION.size(), "the set of action types is unchanged");
    }

    @Test
    void holdsAnyAcceptsEitherNameAndNothingElse() {
        User boss = user("boss@k", 2L);
        when(authorities.snapshot("boss@k")).thenReturn(new AuthorityService.Snapshot(List.of(), Set.of("POS_RECEIPTS_VOID")));
        assertTrue(approvals.holdsAny(boss, PosPermissions.VOID));
        assertFalse(approvals.holdsAny(boss, PosPermissions.RESTORE));
        when(authorities.snapshot("boss@k")).thenReturn(new AuthorityService.Snapshot(List.of(), Set.of("VOID_SALE")));
        assertTrue(approvals.holdsAny(boss, PosPermissions.VOID));
        assertTrue(approvals.holdsAny(boss, PosPermissions.RESTORE));
        when(authorities.snapshot("boss@k")).thenReturn(new AuthorityService.Snapshot(List.of(), Set.of("POS_SALE")));
        assertFalse(approvals.holdsAny(boss, PosPermissions.VOID));
    }

    @Test
    void anApproverWithOnlyTheNewPermissionIssuesTheToken() {
        for (var pair : List.of(new String[] {"POS_RECEIPTS_VOID", "VOID_SALE"}, new String[] {"POS_RECEIPTS_RESTORE", "RESTORE_SALE"},
                new String[] {"POS_RECEIPTS_REFUND_APPROVE", "POS_REFUND"},
                new String[] {"POS_REGISTER_DISCOUNT_OVER_LIMIT", "DISCOUNT_OVER_LIMIT"}, new String[] {"POS_REGISTER_PRICE_OVERRIDE", "PRICE_OVERRIDE"})) {
            approverHolding(pair[0]);
            ApprovalService.Issued issued = approve(pair[1]);
            assertNotNull(issued.token(), pair[1]);
            assertEquals(2L, issued.approverId());
            assertEquals(pair[1], issued.actionType());
        }
    }

    @Test
    void anApproverWithOnlyTheLegacyPermissionStillIssuesTheToken() {
        for (var pair : List.of(new String[] {"VOID_SALE", "VOID_SALE"}, new String[] {"VOID_SALE", "RESTORE_SALE"}, new String[] {"POS_REFUND", "POS_REFUND"},
                new String[] {"DISCOUNT_OVER_LIMIT", "DISCOUNT_OVER_LIMIT"}, new String[] {"PRICE_OVERRIDE", "PRICE_OVERRIDE"})) {
            approverHolding(pair[0]);
            assertNotNull(approve(pair[1]).token(), pair[0] + " -> " + pair[1]);
        }
    }

    @Test
    void aNeighbouringPermissionDoesNotApprove() {
        // may void but not restore (new permissions are separate rights)
        approverHolding("POS_RECEIPTS_VOID");
        assertThrows(ApiException.class, () -> approve("RESTORE_SALE"));
        // may refund (the doer's right) but not approve someone else's refund
        approverHolding("POS_RECEIPTS_REFUND");
        assertThrows(ApiException.class, () -> approve("POS_REFUND"));
        // a discount right is not the over-limit right
        approverHolding("POS_REGISTER_DISCOUNT");
        assertThrows(ApiException.class, () -> approve("DISCOUNT_OVER_LIMIT"));
        // a till user approves nothing
        approverHolding("POS_REGISTER_SELL", "POS_RECEIPTS_VIEW");
        for (String action : ApprovalService.REQUIRED_PERMISSION.keySet()) {
            assertThrows(ApiException.class, () -> approve(action), action);
        }
    }

    @Test
    void everyApprovalIncludingRefundRequiresAPositiveAmount() {
        approverHolding("POS_RECEIPTS_REFUND_APPROVE");
        assertThrows(ApiException.class, () -> approvals.issue(new ApprovalService.Request("POS_REFUND", 5L, null, "boss@k", "pw", "ok")));
        assertThrows(ApiException.class, () -> approvals.issue(new ApprovalService.Request("POS_REFUND", 5L, BigDecimal.ZERO, "boss@k", "pw", "ok")));
        assertNotNull(approvals.issue(new ApprovalService.Request("POS_REFUND", 5L, new BigDecimal("10"), "boss@k", "pw", "ok")).token());
        approverHolding("POS_RECEIPTS_VOID");
        assertThrows(ApiException.class, () -> approvals.issue(new ApprovalService.Request("VOID_SALE", 5L, null, "boss@k", "pw", "ok")));
    }

    @Test
    void nobodyApprovesTheirOwnAction() {
        when(authorities.snapshot("till@k")).thenReturn(new AuthorityService.Snapshot(List.of(), Set.of("POS_RECEIPTS_VOID")));
        assertThrows(ApiException.class, () -> approvals.issue(new ApprovalService.Request("VOID_SALE", 5L, new BigDecimal("10"), "till@k", "pw", "ok")));
    }
}
