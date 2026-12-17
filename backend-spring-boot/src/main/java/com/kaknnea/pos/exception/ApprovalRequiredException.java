package com.kaknnea.pos.exception;

/**
 * The caller lacks the right for this action and presented no valid manager approval. Answered 403 with
 * {@code code=APPROVAL_REQUIRED} and the {@code actionType} to approve, so an app can open its approval dialog and retry.
 */
public class ApprovalRequiredException extends RuntimeException {
    private final String actionType;
    private final Long targetId;
    private final java.math.BigDecimal amount;

    public ApprovalRequiredException(String message, String actionType) {
        this(message, actionType, null, null);
    }

    /** {@code targetId} and {@code amount} are what the approval token must be bound to (the app passes them to POST /api/approvals). */
    public ApprovalRequiredException(String message, String actionType, Long targetId, java.math.BigDecimal amount) {
        super(message);
        this.actionType = actionType;
        this.targetId = targetId;
        this.amount = amount;
    }

    public Long getTargetId() {
        return targetId;
    }

    public java.math.BigDecimal getAmount() {
        return amount;
    }

    public String getActionType() {
        return actionType;
    }
}
