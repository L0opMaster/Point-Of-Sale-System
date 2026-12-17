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
        VOID_WITHOUT_APPROVAL(PosPermissions.VOID, "VOID_SALE", false),
        RESTORE_WITHOUT_APPROVAL(PosPermissions.RESTORE, "RESTORE_SALE", false),
        DISCOUNT_OVER_LIMIT(PosPermissions.DISCOUNT_OVER_LIMIT, "DISCOUNT_OVER_LIMIT", false),
        PRICE_OVERRIDE(PosPermissions.PRICE_OVERRIDE, "PRICE_OVERRIDE", false),
        CASH_OVER_LIMIT(ShiftPermissions.CASH_OUT_OVER_LIMIT, "CASH_EVENT_OVERLIMIT", false),
        CASH_EVENT_NO_REASON(List.of(), null, false),
        RECEIPT_REPRINT_LIMIT(PosPermissions.RECEIPTS_REPRINT_ANY, null, false),
        /** Another store's receipts are never listed to a till user, in either mode (decided for the first release). */
        RECEIPT_LIST_OTHER_STORE(PosPermissions.RECEIPTS_VIEW_ALL, null, true),
        /** A refund by someone without POS_REFUND was refused before this release; AUDIT mode must not loosen that. */
        REFUND_WITHOUT_APPROVAL(PosPermissions.REFUND, "POS_REFUND", true),
        /** A void needs a reason (plain input requirement: logged in AUDIT mode, refused in ENFORCE mode). */
        VOID_NO_REASON(List.of(), null, false),
        /** A store the caller may not use was named (purchasing, returns, opening stock) or listed: logged in AUDIT mode, refused in ENFORCE mode. */
        STORE_SCOPE_VIOLATION(List.of(), null, false),
        /** Not a violation: a request named no store and the only store in the database was used (logged as a NOTICE). */
        STORE_FALLBACK_ONLY_STORE(List.of(), null, false),
        /** Not a violation: an order arrived for a table that has no store yet, so it carries none (logged as a NOTICE). */
        TABLE_WITHOUT_STORE(List.of(), null, false),
        /** Not a violation: a receipt header was asked for by a caller whose store is not known, so the company header was used (logged as a NOTICE). */
        RECEIPT_HEADER_WITHOUT_STORE(List.of(), null, false);

        /** Holding ANY of these lets the caller do the action alone (the new granular permission and the legacy one); empty = no right exists. */
        final List<String> permissions;
        final String actionType;
        final boolean alwaysEnforced;

        Rule(List<String> permissions, String actionType, boolean alwaysEnforced) {
            this.permissions = permissions;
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

    /** True when the caller holds ANY of the permissions (the new granular name or its legacy equivalent). The OWNER role holds all of them. */
    public boolean callerAny(List<String> permissions) {
        if (permissions == null) {
            return false;
        }
        for (String permission : permissions) {
            if (caller(permission)) {
                return true;
            }
        }
        return false;
    }

    /** May the caller discount up to the store limit? */
    public boolean mayDiscount() {
        return callerAny(PosPermissions.DISCOUNT);
    }

    /** May the caller discount above the limit without approval? */
    public boolean mayDiscountOverLimit() {
        return callerAny(PosPermissions.DISCOUNT_OVER_LIMIT);
    }

    /** May the caller refund (rather than only ask a refund approver to)? */
    public boolean mayRefund() {
        return callerAny(PosPermissions.REFUND);
    }

    /** Does the caller see every store's and every cashier's receipts? */
    public boolean seesEveryReceipt() {
        return callerAny(PosPermissions.RECEIPTS_VIEW_ALL);
    }

    /** May the caller reprint a receipt from any day? */
    public boolean mayReprintAny() {
        return callerAny(PosPermissions.RECEIPTS_REPRINT_ANY);
    }

    /**
     * @return the approver's user id when a token approved it; empty when the caller holds the right (or, in AUDIT mode, when
     *         the violation was only logged)
     * @throws ApprovalRequiredException when refused
     */
    public Optional<Long> require(Rule rule, List<String> tokens, Long targetId, BigDecimal amount, Long storeId, Long saleId, String detail) {
        if (callerAny(rule.permissions)) {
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
            throw new ApprovalRequiredException(messageFor(rule), rule.actionType == null ? rule.name() : rule.actionType, targetId,
                    amount == null ? null : amount.setScale(2, java.math.RoundingMode.HALF_UP));
        }
        insert(rule, mode, storeId, saleId, amount, detail);
        return Optional.empty();
    }

    /**
     * The discount rule for ANY path that takes money off: no right to discount at all, or above the store's limit, needs
     * DISCOUNT_OVER_LIMIT or an approval token bound to this amount. {@code gross} is what the discount is a share of.
     */
    public void requireDiscount(BigDecimal discount, BigDecimal gross, List<String> tokens, Long storeId, Long saleId, String detail) {
        if (discount == null || discount.signum() <= 0 || mayDiscountOverLimit()) {
            return;
        }
        boolean within = mayDiscount() && gross != null && gross.signum() > 0
                && discount.multiply(new BigDecimal("100")).compareTo(gross.multiply(policy.discountLimitPercent(storeId))) <= 0;
        if (!within) {
            require(Rule.DISCOUNT_OVER_LIMIT, tokens, null, discount, storeId, saleId,
                    detail + ": " + discount.setScale(2, java.math.RoundingMode.HALF_UP) + " of "
                            + (gross == null ? "?" : gross.setScale(2, java.math.RoundingMode.HALF_UP)));
        }
    }

    /** Non-throwing check for offline sale replay: reports whether an already-paid offline discount exceeded policy. */
    public boolean isDiscountOverLimit(BigDecimal discount, BigDecimal gross, Long storeId) {
        if (discount == null || discount.signum() <= 0 || mayDiscountOverLimit()) {
            return false;
        }
        return !(mayDiscount() && gross != null && gross.signum() > 0
                && discount.multiply(new BigDecimal("100")).compareTo(gross.multiply(policy.discountLimitPercent(storeId))) <= 0);
    }

    /** True when violations are refused (ENFORCE mode). */
    public boolean enforcing() {
        return policy.mode() == SecurityPolicyService.Mode.ENFORCE;
    }

    /** True when this rule is refused now: always for an always-enforced rule, else in ENFORCE mode. */
    public boolean enforces(Rule rule) {
        return rule.alwaysEnforced || enforcing();
    }

    /** Records a violation without any approval path (used for rules that are plain input requirements). */
    public void logViolation(Rule rule, Long storeId, Long saleId, BigDecimal amount, String detail) {
        insert(rule, enforces(rule) ? "ENFORCE" : "AUDIT", storeId, saleId, amount, detail);
    }

    /**
     * Like {@link #logViolation} but written in its own transaction, so the record survives when the caller then refuses the
     * request (an exception rolls the caller's own transaction back, and a plain insert with it).
     */
    public void logViolationDurably(Rule rule, Long storeId, Long saleId, BigDecimal amount, String detail) {
        String mode = enforces(rule) ? "ENFORCE" : "AUDIT";
        newTransaction.executeWithoutResult(s -> insert(rule, mode, storeId, saleId, amount, detail));
    }

    /** A harmless fact worth keeping (mode NOTICE), written in its own transaction so it also works from read-only requests. */
    public void logNoticeDurably(Rule rule, Long storeId, String detail) {
        newTransaction.executeWithoutResult(s -> insert(rule, "NOTICE", storeId, null, null, detail));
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
            case RECEIPT_LIST_OTHER_STORE -> "Only receipts of your own store can be listed";
            case REFUND_WITHOUT_APPROVAL -> "This refund needs a manager's approval";
            case VOID_NO_REASON -> "A reason is required to void a sale";
            case STORE_SCOPE_VIOLATION -> "You are not authorized for this store";
            case STORE_FALLBACK_ONLY_STORE -> "The only store was used";
            case TABLE_WITHOUT_STORE -> "This table has no store yet";
            case RECEIPT_HEADER_WITHOUT_STORE -> "The company receipt header was used: no store is known";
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
