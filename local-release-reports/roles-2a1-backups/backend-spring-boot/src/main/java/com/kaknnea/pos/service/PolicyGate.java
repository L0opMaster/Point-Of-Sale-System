package com.kaknnea.pos.service;

import com.kaknnea.pos.exception.ApprovalRequiredException;
import com.kaknnea.pos.util.RoleUtil;
import com.kaknnea.pos.util.SecurityUtil;
import java.math.BigDecimal;
import java.util.List;
import java.util.Optional;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Service;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.TransactionDefinition;
import org.springframework.transaction.support.TransactionTemplate;

/**
 * The single place where "this action needs a right the caller may not hold" is decided:
 * <ol>
 *   <li>the caller holds the right (the OWNER role holds all) - allowed, nothing logged;</li>
 *   <li>a valid one-time approval token for exactly this action is presented - allowed, the approver is recorded;</li>
 *   <li>otherwise a VIOLATION: logged with who, where, which sale, how much and which rule; then, in AUDIT mode, allowed;
 *       in ENFORCE mode (and always for a rule marked {@code alwaysEnforced}) refused with 403 APPROVAL_REQUIRED.</li>
 * </ol>
 * A refusal is logged in its own transaction so the row survives the rollback of the refused request.
 */
@Service
public class PolicyGate {

    public enum Rule {
        VOID_WITHOUT_APPROVAL("VOID_SALE", "VOID_SALE", false),
        RESTORE_WITHOUT_APPROVAL("VOID_SALE", "RESTORE_SALE", false),
        DISCOUNT_OVER_LIMIT("DISCOUNT_OVER_LIMIT", "DISCOUNT_OVER_LIMIT", false),
        PRICE_OVERRIDE("PRICE_OVERRIDE", "PRICE_OVERRIDE", false),
        CASH_OVER_LIMIT("SHIFT_MANAGE", "CASH_EVENT_OVERLIMIT", false),
        CASH_EVENT_NO_REASON(null, null, false),
        RECEIPT_REPRINT_LIMIT("REPORTS_VIEW", null, false),
        /** A refund by someone without POS_REFUND was refused before this release; AUDIT mode must not loosen that. */
        REFUND_WITHOUT_APPROVAL("POS_REFUND", "POS_REFUND", true);

        final String permission;
        final String actionType;
        final boolean alwaysEnforced;

        Rule(String permission, String actionType, boolean alwaysEnforced) {
            this.permission = permission;
            this.actionType = actionType;
            this.alwaysEnforced = alwaysEnforced;
        }
    }

    private final SecurityPolicyService policy;
    private final ApprovalService approvals;
    private final JdbcTemplate jdbc;
    private final TransactionTemplate newTransaction;

    public PolicyGate(SecurityPolicyService policy, ApprovalService approvals, JdbcTemplate jdbc, PlatformTransactionManager tm) {
        this.policy = policy;
        this.approvals = approvals;
        this.jdbc = jdbc;
        this.newTransaction = new TransactionTemplate(tm);
        this.newTransaction.setPropagationBehavior(TransactionDefinition.PROPAGATION_REQUIRES_NEW);
    }

    public boolean caller(String permission) {
        return permission != null && RoleUtil.hasAuthority("PERM_" + permission);
    }

    /**
     * @return the approver's user id when a token approved it; empty when the caller holds the right (or, in AUDIT mode, when
     *         the violation was only logged)
     * @throws ApprovalRequiredException when refused
     */
    public Optional<Long> require(Rule rule, List<String> tokens, Long targetId, BigDecimal amount, Long storeId, Long saleId, String detail) {
        if (caller(rule.permission)) {
            return Optional.empty();
        }
        if (rule.actionType != null && tokens != null) {
            for (String t : tokens) {
                Optional<Long> approver = approvals.consume(t, rule.actionType, targetId, amount,
                        rule.actionType + (saleId != null ? ":sale:" + saleId : targetId != null ? ":" + targetId : ""));
                if (approver.isPresent()) {
                    return approver;
                }
            }
        }
        boolean enforce = rule.alwaysEnforced || policy.mode() == SecurityPolicyService.Mode.ENFORCE;
        String mode = enforce ? "ENFORCE" : "AUDIT";
        if (enforce) {
            newTransaction.executeWithoutResult(s -> insert(rule, mode, storeId, saleId, amount, detail));
            throw new ApprovalRequiredException(messageFor(rule), rule.actionType == null ? rule.name() : rule.actionType);
        }
        insert(rule, mode, storeId, saleId, amount, detail);
        return Optional.empty();
    }

    /** True when violations are refused (ENFORCE mode). */
    public boolean enforcing() {
        return policy.mode() == SecurityPolicyService.Mode.ENFORCE;
    }

    /** Records a violation without any approval path (used for rules that are plain input requirements). */
    public void logViolation(Rule rule, Long storeId, Long saleId, BigDecimal amount, String detail) {
        insert(rule, enforcing() ? "ENFORCE" : "AUDIT", storeId, saleId, amount, detail);
    }

    private static String messageFor(Rule rule) {
        return switch (rule) {
            case VOID_WITHOUT_APPROVAL -> "Voiding this sale needs a manager's approval";
            case RESTORE_WITHOUT_APPROVAL -> "Restoring this sale needs a manager's approval";
            case DISCOUNT_OVER_LIMIT -> "This discount is above your limit and needs a manager's approval";
            case PRICE_OVERRIDE -> "Changing the price needs a manager's approval";
            case CASH_OVER_LIMIT -> "This cash amount is above the limit and needs a manager's approval";
            case CASH_EVENT_NO_REASON -> "A reason is required for a cash event";
            case RECEIPT_REPRINT_LIMIT -> "Only receipts of the current shift or day can be reprinted";
            case REFUND_WITHOUT_APPROVAL -> "This refund needs a manager's approval";
        };
    }

    private void insert(Rule rule, String mode, Long storeId, Long saleId, BigDecimal amount, String detail) {
        String email = SecurityUtil.currentUsername();
        List<Long> ids = email == null ? List.of() : jdbc.queryForList("select id from users where email = ?", Long.class, email);
        jdbc.update("insert into permission_violations (`rule`, mode, user_id, user_email, store_id, sale_id, amount, detail) values (?,?,?,?,?,?,?,?)",
                rule.name(), mode, ids.isEmpty() ? null : ids.get(0), email, storeId, saleId,
                amount == null ? null : amount.setScale(2, java.math.RoundingMode.HALF_UP),
                detail == null ? null : (detail.length() > 255 ? detail.substring(0, 255) : detail));
    }
}
