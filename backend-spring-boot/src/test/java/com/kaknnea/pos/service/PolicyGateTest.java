package com.kaknnea.pos.service;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyLong;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.mockingDetails;
import static org.mockito.Mockito.when;

import com.kaknnea.pos.exception.ApprovalRequiredException;
import java.math.BigDecimal;
import java.util.Arrays;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.transaction.PlatformTransactionManager;

/**
 * A POS rule is satisfied by ANY of its permissions: the new granular one or its legacy equivalent (PosPermissions). No database: the
 * caller's authorities are set on the security context, the policy mode and the database are mocks.
 */
class PolicyGateTest {

    private SecurityPolicyService policy;
    private ApprovalService approvals;
    private JdbcTemplate jdbc;
    private PolicyGate gate;

    @BeforeEach
    void setUp() {
        policy = mock(SecurityPolicyService.class);
        approvals = mock(ApprovalService.class);
        jdbc = mock(JdbcTemplate.class);
        gate = new PolicyGate(policy, approvals, jdbc, mock(PlatformTransactionManager.class));
        when(policy.mode()).thenReturn(SecurityPolicyService.Mode.ENFORCE);
        when(policy.discountLimitPercent(any())).thenReturn(new BigDecimal("10"));
    }

    @AfterEach
    void clear() {
        SecurityContextHolder.clearContext();
    }

    private void signIn(String... permissions) {
        var authorities = Arrays.stream(permissions).map(p -> new SimpleGrantedAuthority("PERM_" + p)).toList();
        SecurityContextHolder.getContext().setAuthentication(new UsernamePasswordAuthenticationToken("till@k", "x", authorities));
    }

    private long violationsLogged() {
        return mockingDetails(jdbc).getInvocations().stream()
                .filter(i -> i.getMethod().getName().equals("update") && String.valueOf(i.getArguments()[0]).contains("permission_violations")).count();
    }

    private Optional<Long> require(PolicyGate.Rule rule) {
        return gate.require(rule, null, 1L, new BigDecimal("10"), 1L, 1L, "test");
    }

    // ── the rules name the new permission first, then the legacy one ─────

    @Test
    void everyPosRuleListsTheNewPermissionAndItsLegacyEquivalent() {
        Map<PolicyGate.Rule, List<String>> expected = Map.of(
                PolicyGate.Rule.VOID_WITHOUT_APPROVAL, List.of("POS_RECEIPTS_VOID", "VOID_SALE"),
                PolicyGate.Rule.RESTORE_WITHOUT_APPROVAL, List.of("POS_RECEIPTS_RESTORE", "VOID_SALE"),
                PolicyGate.Rule.DISCOUNT_OVER_LIMIT, List.of("POS_REGISTER_DISCOUNT_OVER_LIMIT", "DISCOUNT_OVER_LIMIT"),
                PolicyGate.Rule.PRICE_OVERRIDE, List.of("POS_REGISTER_PRICE_OVERRIDE", "PRICE_OVERRIDE"),
                PolicyGate.Rule.REFUND_WITHOUT_APPROVAL, List.of("POS_RECEIPTS_REFUND", "POS_REFUND"),
                PolicyGate.Rule.RECEIPT_REPRINT_LIMIT, List.of("POS_RECEIPTS_REPRINT_ANY"),
                PolicyGate.Rule.RECEIPT_LIST_OTHER_STORE, List.of("POS_RECEIPTS_VIEW_ALL"),
                PolicyGate.Rule.CASH_OVER_LIMIT, List.of("SHIFTS_CASH_OUT_OVER_LIMIT"));
        expected.forEach((rule, perms) -> assertEquals(perms, rule.permissions, rule.name()));
        // the plain input requirements and notices have no right behind them
        for (var rule : List.of(PolicyGate.Rule.CASH_EVENT_NO_REASON, PolicyGate.Rule.VOID_NO_REASON, PolicyGate.Rule.STORE_SCOPE_VIOLATION,
                PolicyGate.Rule.STORE_FALLBACK_ONLY_STORE, PolicyGate.Rule.TABLE_WITHOUT_STORE, PolicyGate.Rule.RECEIPT_HEADER_WITHOUT_STORE)) {
            assertTrue(rule.permissions.isEmpty(), rule.name());
        }
        // the action type names are the wire contract with the apps: unchanged
        assertEquals("VOID_SALE", PolicyGate.Rule.VOID_WITHOUT_APPROVAL.actionType);
        assertEquals("RESTORE_SALE", PolicyGate.Rule.RESTORE_WITHOUT_APPROVAL.actionType);
        assertEquals("POS_REFUND", PolicyGate.Rule.REFUND_WITHOUT_APPROVAL.actionType);
    }

    // ── holding EITHER name lets the caller act alone; holding neither is a violation ─

    @Test
    void theNewPermissionAloneOrTheLegacyAloneSatisfiesTheRule_neitherDoesNot() {
        for (PolicyGate.Rule rule : List.of(PolicyGate.Rule.VOID_WITHOUT_APPROVAL, PolicyGate.Rule.RESTORE_WITHOUT_APPROVAL,
                PolicyGate.Rule.DISCOUNT_OVER_LIMIT, PolicyGate.Rule.PRICE_OVERRIDE, PolicyGate.Rule.REFUND_WITHOUT_APPROVAL,
                PolicyGate.Rule.RECEIPT_REPRINT_LIMIT, PolicyGate.Rule.RECEIPT_LIST_OTHER_STORE)) {
            for (String perm : rule.permissions) {
                signIn(perm);
                assertEquals(Optional.empty(), require(rule), rule.name() + " should pass for " + perm);
            }
            signIn("CASH_EVENT");
            assertThrows(ApprovalRequiredException.class, () -> require(rule), rule.name() + " must refuse a caller with neither (ENFORCE)");
        }
        assertEquals(0, violationsLogged() - 7, "only the seven refusals were logged, the holders left no trace");
    }

    @Test
    void auditModeLogsAViolationAndLetsItThrough_aHolderOfEitherNameLeavesNoTrace() {
        when(policy.mode()).thenReturn(SecurityPolicyService.Mode.AUDIT);
        signIn("POS_RECEIPTS_VOID");
        assertEquals(Optional.empty(), require(PolicyGate.Rule.VOID_WITHOUT_APPROVAL));
        signIn("VOID_SALE");
        assertEquals(Optional.empty(), require(PolicyGate.Rule.VOID_WITHOUT_APPROVAL));
        assertEquals(0, violationsLogged());
        signIn("POS_SALE");
        assertEquals(Optional.empty(), require(PolicyGate.Rule.VOID_WITHOUT_APPROVAL), "AUDIT lets it through");
        assertEquals(1, violationsLogged(), "... and logs it");
    }

    @Test
    void aRefundWithoutTheRightIsRefusedEvenInAuditMode_theRuleIsAlwaysEnforced() {
        when(policy.mode()).thenReturn(SecurityPolicyService.Mode.AUDIT);
        signIn("POS_SALE");
        assertThrows(ApprovalRequiredException.class, () -> require(PolicyGate.Rule.REFUND_WITHOUT_APPROVAL));
        signIn("POS_RECEIPTS_REFUND");
        assertEquals(Optional.empty(), require(PolicyGate.Rule.REFUND_WITHOUT_APPROVAL));
        signIn("POS_REFUND");
        assertEquals(Optional.empty(), require(PolicyGate.Rule.REFUND_WITHOUT_APPROVAL));
        // approving someone else's refund is a different right: it does not let you refund yourself
        signIn("POS_RECEIPTS_REFUND_APPROVE");
        assertThrows(ApprovalRequiredException.class, () -> require(PolicyGate.Rule.REFUND_WITHOUT_APPROVAL));
    }

    @Test
    void voidAndRestoreAreSeparateRightsForTheNewPermissions_butOneRightForTheLegacyPermission() {
        signIn("POS_RECEIPTS_VOID");
        assertEquals(Optional.empty(), require(PolicyGate.Rule.VOID_WITHOUT_APPROVAL));
        assertThrows(ApprovalRequiredException.class, () -> require(PolicyGate.Rule.RESTORE_WITHOUT_APPROVAL));
        signIn("POS_RECEIPTS_RESTORE");
        assertEquals(Optional.empty(), require(PolicyGate.Rule.RESTORE_WITHOUT_APPROVAL));
        assertThrows(ApprovalRequiredException.class, () -> require(PolicyGate.Rule.VOID_WITHOUT_APPROVAL));
        signIn("VOID_SALE");
        assertEquals(Optional.empty(), require(PolicyGate.Rule.VOID_WITHOUT_APPROVAL));
        assertEquals(Optional.empty(), require(PolicyGate.Rule.RESTORE_WITHOUT_APPROVAL));
    }

    @Test
    void aValidApprovalTokenStillLetsACallerWithNoRightThrough() {
        signIn("POS_SALE");
        when(approvals.consume(eq("tok"), eq("VOID_SALE"), anyLong(), any(), any())).thenReturn(Optional.of(42L));
        assertEquals(Optional.of(42L), gate.require(PolicyGate.Rule.VOID_WITHOUT_APPROVAL, List.of("tok"), 1L, new BigDecimal("10"), 1L, 1L, "test"));
        assertEquals(0, violationsLogged());
    }

    // ── the helpers every hand-written check now uses ──────────────────────

    @Test
    void theHelpersAcceptEitherNameAndNothingElse() {
        signIn("POS_REGISTER_DISCOUNT");
        assertTrue(gate.mayDiscount());
        assertFalse(gate.mayDiscountOverLimit());
        signIn("DISCOUNT_APPLY");
        assertTrue(gate.mayDiscount());
        signIn("POS_REGISTER_DISCOUNT_OVER_LIMIT");
        assertTrue(gate.mayDiscountOverLimit());
        assertFalse(gate.mayDiscount(), "over the limit is not within it: they are two rights");
        signIn("DISCOUNT_OVER_LIMIT");
        assertTrue(gate.mayDiscountOverLimit());

        signIn("POS_RECEIPTS_REFUND");
        assertTrue(gate.mayRefund());
        signIn("POS_REFUND");
        assertTrue(gate.mayRefund());
        signIn("POS_RECEIPTS_REFUND_APPROVE");
        assertFalse(gate.mayRefund());

        signIn("POS_RECEIPTS_VIEW_ALL");
        assertTrue(gate.seesEveryReceipt());
        assertFalse(gate.mayReprintAny());
        signIn("POS_RECEIPTS_REPRINT_ANY");
        assertTrue(gate.mayReprintAny());
        assertFalse(gate.seesEveryReceipt());
        signIn("REPORTS_VIEW");
        assertFalse(gate.seesEveryReceipt(), "REPORTS_VIEW was purged (11.3)");
        assertFalse(gate.mayReprintAny());

        signIn("POS_REGISTER_SELL", "POS_RECEIPTS_VIEW");
        assertFalse(gate.mayDiscount());
        assertFalse(gate.mayRefund());
        assertFalse(gate.seesEveryReceipt());
        assertFalse(gate.mayReprintAny());
    }

    @Test
    void callerAnyHandlesNothingGracefully() {
        assertFalse(gate.callerAny(null));
        assertFalse(gate.callerAny(List.of()));
        assertFalse(gate.callerAny(List.of("POS_SALE")), "no one is signed in");
    }

    // ── a discount is "within the limit" only for a holder of a discount right ─

    @Test
    void aDiscountWithinTheLimitNeedsADiscountRight_eitherName() {
        for (String perm : List.of("POS_REGISTER_DISCOUNT", "DISCOUNT_APPLY")) {
            signIn(perm);
            gate.requireDiscount(new BigDecimal("10"), new BigDecimal("100"), null, 1L, 1L, "t"); // exactly 10 %: within
        }
        assertEquals(0, violationsLogged());
        signIn("POS_REGISTER_DISCOUNT");
        assertThrows(ApprovalRequiredException.class, () -> gate.requireDiscount(new BigDecimal("50"), new BigDecimal("100"), null, 1L, 1L, "t"),
                "above the limit needs the over-limit right");
        signIn("POS_SALE");
        assertThrows(ApprovalRequiredException.class, () -> gate.requireDiscount(new BigDecimal("1"), new BigDecimal("100"), null, 1L, 1L, "t"),
                "no discount right at all: even a small discount needs approval");
    }

    @Test
    void aDiscountAboveTheLimitPassesForTheOverLimitRight_eitherName() {
        for (String perm : List.of("POS_REGISTER_DISCOUNT_OVER_LIMIT", "DISCOUNT_OVER_LIMIT")) {
            signIn(perm);
            gate.requireDiscount(new BigDecimal("90"), new BigDecimal("100"), null, 1L, 1L, "t");
        }
        assertEquals(0, violationsLogged());
    }
}
