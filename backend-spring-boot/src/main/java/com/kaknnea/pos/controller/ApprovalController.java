package com.kaknnea.pos.controller;

import com.kaknnea.pos.service.ApprovalService;
import jakarta.validation.Valid;
import jakarta.validation.constraints.NotBlank;
import java.math.BigDecimal;
import lombok.Data;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

/**
 * POST /api/approvals: a manager types their e-mail and password on the till; the SERVER checks them and answers with a
 * short-lived one-time token for exactly one action. The app only collects the credentials and forwards the token.
 */
@RestController
@RequestMapping("/api/approvals")
public class ApprovalController {

    private final ApprovalService approvalService;

    public ApprovalController(ApprovalService approvalService) {
        this.approvalService = approvalService;
    }

    @Data
    public static class ApprovalRequest {
        @NotBlank
        private String actionType;
        private Long targetId;
        private BigDecimal amount;
        @NotBlank
        private String approverEmail;
        @NotBlank
        private String approverPassword;
        private String reason;
    }

    @Data
    public static class ApprovalResponse {
        private String token;
        private String actionType;
        private Long approverId;
        private int expiresInSeconds;
    }

    @PostMapping
    @PreAuthorize("hasAnyAuthority('PERM_CASH_EVENT', 'PERM_SHIFTS_CASH_OUT', 'PERM_POS_REFUND', 'PERM_POS_REGISTER_VIEW', "
            + "'PERM_POS_RECEIPTS_VIEW', 'PERM_POS_RECEIPTS_REFUND')")
    public ApprovalResponse approve(@Valid @RequestBody ApprovalRequest request) {
        var issued = approvalService.issue(new ApprovalService.Request(request.getActionType(), request.getTargetId(),
                request.getAmount(), request.getApproverEmail(), request.getApproverPassword(), request.getReason()));
        ApprovalResponse out = new ApprovalResponse();
        out.setToken(issued.token());
        out.setActionType(issued.actionType());
        out.setApproverId(issued.approverId());
        out.setExpiresInSeconds(issued.expiresInSeconds());
        return out;
    }
}
