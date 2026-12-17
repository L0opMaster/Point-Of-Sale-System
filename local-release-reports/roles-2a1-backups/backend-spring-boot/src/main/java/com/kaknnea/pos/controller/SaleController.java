package com.kaknnea.pos.controller;

import com.kaknnea.pos.dto.KitchenTicketDtos;
import com.kaknnea.pos.dto.SaleDtos;
import com.kaknnea.pos.service.EmailService;
import com.kaknnea.pos.service.KitchenTicketService;
import com.kaknnea.pos.service.SaleService;
import com.kaknnea.pos.service.ShiftService;
import jakarta.validation.Valid;
import java.time.Instant;
import java.util.List;
import java.util.Map;
import org.springframework.http.MediaType;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;

@RestController
@RequestMapping("/api/pos/sales")
public class SaleController {
    private final SaleService saleService;
    private final ShiftService shiftService;
    private final EmailService emailService;
    private final KitchenTicketService kitchenTicketService;

    public SaleController(SaleService saleService, ShiftService shiftService,
                          EmailService emailService, KitchenTicketService kitchenTicketService) {
        this.saleService = saleService;
        this.shiftService = shiftService;
        this.emailService = emailService;
        this.kitchenTicketService = kitchenTicketService;
    }

    @PostMapping
    @PreAuthorize("hasAuthority('PERM_POS_SALE')")
    public SaleDtos.SaleResponse create(@Valid @RequestBody SaleDtos.SaleCreateRequest request) {
        return saleService.create(request);
    }

    @PutMapping("/{id}")
    @PreAuthorize("hasAuthority('PERM_POS_SALE')")
    public SaleDtos.SaleResponse update(@PathVariable Long id, @Valid @RequestBody SaleDtos.SaleCreateRequest request) {
        return saleService.update(id, request);
    }

    @GetMapping("/{id}")
    @PreAuthorize("hasAuthority('PERM_POS_SALE')")
    public SaleDtos.SaleResponse getById(@PathVariable Long id) {
        return saleService.getById(id);
    }

    @PostMapping("/{id}/hold")
    @PreAuthorize("hasAuthority('PERM_POS_SALE')")
    public SaleDtos.SaleResponse hold(@PathVariable Long id) {
        return saleService.hold(id);
    }

    @PutMapping("/{id}/hold")
    @PreAuthorize("hasAuthority('PERM_POS_SALE')")
    public SaleDtos.SaleResponse holdPut(@PathVariable Long id) {
        return saleService.hold(id);
    }

    @PutMapping("/{id}/resume")
    @PreAuthorize("hasAuthority('PERM_POS_SALE')")
    public SaleDtos.SaleResponse resume(@PathVariable Long id) {
        return saleService.resume(id);
    }

    /** Accepts a customer/waiter-submitted order (SUBMITTED -> ACCEPTED). */
    @PostMapping("/{id}/accept")
    @PreAuthorize("hasAuthority('PERM_POS_SALE')")
    public SaleDtos.SaleResponse accept(@PathVariable Long id) {
        return saleService.accept(id);
    }

    /** Rejects a customer/waiter-submitted order (SUBMITTED -> REJECTED). */
    @PostMapping("/{id}/reject")
    @PreAuthorize("hasAuthority('PERM_POS_SALE')")
    public SaleDtos.SaleResponse reject(@PathVariable Long id) {
        return saleService.reject(id);
    }

    /**
     * Every still-SUBMITTED order, replayed in the same shape the live
     * NEW_ORDER WebSocket event uses — lets a POS terminal that just
     * (re)connected catch up on anything it missed while closed or
     * offline. See {@link com.kaknnea.pos.service.SaleService#pendingOrderNotifications}.
     */
    @GetMapping("/pending-review-notifications")
    @PreAuthorize("hasAuthority('PERM_POS_SALE')")
    public java.util.List<java.util.Map<String, Object>> pendingReviewNotifications() {
        return saleService.pendingOrderNotifications();
    }

    /** Creates the kitchen's copy of this (already-ACCEPTED) order. One per sale — a second call is rejected. */
    @PostMapping("/{id}/kitchen-ticket")
    @PreAuthorize("hasAuthority('PERM_POS_SALE')")
    public KitchenTicketDtos.KitchenTicketResponse createKitchenTicket(@PathVariable Long id) {
        return kitchenTicketService.createForManualSend(id);
    }

    /** The kitchen ticket for this sale, or null if none has been created yet. */
    @GetMapping("/{id}/kitchen-ticket")
    @PreAuthorize("hasAuthority('PERM_POS_SALE')")
    public KitchenTicketDtos.KitchenTicketResponse getKitchenTicket(@PathVariable Long id) {
        return kitchenTicketService.getBySaleId(id);
    }

    @PutMapping("/{id}/void")
    @PreAuthorize("hasAuthority('PERM_POS_SALE')")
    public SaleDtos.SaleResponse voidSale(@PathVariable Long id,
            @RequestBody(required = false) java.util.Map<String, String> body) {
        String reason = body != null ? body.get("reason") : null;
        // approvalToken: a manager's one-time approval from POST /api/approvals (see PolicyGate)
        return saleService.voidSale(id, reason, body != null ? body.get("approvalToken") : null);
    }

    /** Reverses a mistaken void/delete — see SaleService#restore's doc comment. */
    @PostMapping("/{id}/restore")
    @PreAuthorize("hasAuthority('PERM_POS_SALE')")
    public SaleDtos.SaleResponse restore(@PathVariable Long id,
            @Valid @RequestBody SaleDtos.RestoreRequest request) {
        return saleService.restore(id, request);
    }

    @DeleteMapping("/{id}")
    @PreAuthorize("hasAuthority('PERM_POS_SALE')")
    public SaleDtos.SaleResponse deleteSale(@PathVariable Long id,
            @RequestParam(required = false) String reason,
            @RequestBody(required = false) java.util.Map<String, String> body) {
        String resolvedReason = reason != null ? reason : (body != null ? body.get("reason") : "Deleted by user");
        // A sale is never deleted, only voided: this is the void path under its old name, with the same approval rule.
        return saleService.deleteSale(id, resolvedReason, body != null ? body.get("approvalToken") : null);
    }

    @PostMapping("/{id}/pay")
    @PreAuthorize("hasAuthority('PERM_POS_SALE')")
    public SaleDtos.SaleResponse pay(@PathVariable Long id, @Valid @RequestBody SaleDtos.PayRequest request) {
        return saleService.pay(id, request);
    }

    @PostMapping("/{id}/credit")
    @PreAuthorize("hasAuthority('PERM_POS_SALE')")
    public SaleDtos.SaleResponse credit(@PathVariable Long id,
            @RequestBody(required = false) SaleDtos.CreditRequest request) {
        return saleService.credit(id, request);
    }

    @PostMapping("/{id}/confirm")
    @PreAuthorize("hasAuthority('PERM_POS_SALE')")
    public SaleDtos.SaleResponse confirm(@PathVariable Long id) {
        return saleService.confirmInvoice(id);
    }

    @PostMapping("/{id}/refund")
    @PreAuthorize("hasAnyAuthority('PERM_POS_REFUND', 'PERM_POS_SALE')")
    public SaleDtos.SaleResponse refund(@PathVariable Long id, @Valid @RequestBody SaleDtos.RefundRequest request) {
        return saleService.refund(id, request);
    }

    @PostMapping("/{id}/repayments")
    @PreAuthorize("hasAuthority('PERM_POS_SALE')")
    public SaleDtos.SaleResponse repay(@PathVariable Long id,
            @Valid @RequestBody SaleDtos.CreditRepaymentRequest request) {
        return saleService.repayCreditSale(id, request);
    }

    @GetMapping("/{id}/receipt")
    @PreAuthorize("hasAuthority('PERM_POS_SALE')")
    public com.kaknnea.pos.dto.ReceiptDtos.ReceiptResponse receipt(@PathVariable Long id) {
        return saleService.receipt(id);
    }

    /** Combined bill view by billNumber (e.g. "BILL-2026-00039") — see SaleService#getBillByNumber's doc comment. Never collides with GET /{id} above: that pattern only ever matches a single path segment, this one always has two ("bill" + the number). */
    @GetMapping("/bill/{billNumber}")
    @PreAuthorize("hasAuthority('PERM_POS_SALE')")
    public com.kaknnea.pos.dto.DiningSessionDtos.BillDetailResponse billByNumber(@PathVariable String billNumber) {
        return saleService.getBillByNumber(billNumber);
    }

    /** Combined multi-table bill view by combinedBillNumber (e.g. "CBILL-2026-00048") — see SaleService#getCombinedBillByNumber's doc comment. */
    @GetMapping("/combined-bill/{combinedBillNumber}")
    @PreAuthorize("hasAuthority('PERM_POS_SALE')")
    public com.kaknnea.pos.dto.DiningSessionDtos.BillDetailResponse combinedBillByNumber(@PathVariable String combinedBillNumber) {
        return saleService.getCombinedBillByNumber(combinedBillNumber);
    }

    @GetMapping(value = "/{id}/invoice.pdf", produces = "application/pdf")
    @PreAuthorize("hasAuthority('PERM_POS_SALE')")
    public byte[] invoicePdf(@PathVariable Long id,
            @RequestParam(required = false, defaultValue = "false") Boolean thermal) {
        return saleService.invoicePdf(id, thermal);
    }

    @PostMapping("/{id}/email")
    @PreAuthorize("hasAuthority('PERM_POS_SALE')")
    public Map<String, Object> emailInvoice(@PathVariable Long id,
            @RequestBody Map<String, String> body) {
        String recipientEmail = body.get("email");
        if (recipientEmail == null || recipientEmail.isBlank()) {
            throw new IllegalArgumentException("Email is required");
        }
        var receipt = saleService.receipt(id);
        String customerName = receipt.getCustomerName();
        byte[] pdf = saleService.invoicePdf(id, false);
        emailService.sendReceipt(recipientEmail, customerName, receipt, pdf);
        return Map.of("success", true, "message", "Invoice emailed to " + recipientEmail);
    }

    @GetMapping("/active-shift")
    @PreAuthorize("hasAuthority('PERM_POS_SALE')")
    public java.util.List<SaleDtos.SaleResponse> listByActiveShift(
            @RequestParam(required = false, defaultValue = "PAID") String status,
            @RequestParam(required = false) Integer page,
            @RequestParam(required = false) Integer size) {
        var currentShift = shiftService.getCurrentShift();
        if (currentShift == null) {
            return java.util.List.of();
        }
        // No page/size → the whole shift (unchanged); with either → one page.
        return saleService.listByShift(currentShift.getId(), status, page, size);
    }

    /** The waiter app's "Submitted"/"Accepted" orders: on hold with no kitchen ticket yet. */
    @GetMapping("/awaiting-kitchen")
    @PreAuthorize("hasAuthority('PERM_POS_SALE')")
    public java.util.List<SaleDtos.SaleResponse> listAwaitingKitchenTicket() {
        return saleService.listAwaitingKitchenTicket();
    }

    @GetMapping
    @PreAuthorize("hasAnyAuthority('PERM_POS_SALE', 'PERM_REPORTS_VIEW')")
    public java.util.List<SaleDtos.SaleResponse> listSales(
            @RequestParam(required = false) String status,
            @RequestParam(required = false) Long shiftId,
            @RequestParam(required = false) Instant dateFrom,
            @RequestParam(required = false) Instant dateTo,
            @RequestParam(required = false) String query) {
        return saleService.listFiltered(shiftId, status, dateFrom, dateTo, query);
    }

    @PostMapping("/maintenance/migrate-legacy-confirmed-holds")
    @PreAuthorize("hasAuthority('PERM_SETTINGS_MANAGE')")
    public java.util.Map<String, Object> migrateLegacyConfirmedHolds() {
        int migrated = saleService.migrateLegacyConfirmedHolds();
        return java.util.Map.of("migratedCount", migrated);
    }

    // ── Deprecated: estimate endpoints moved to EstimateController ─────────
    // Keep backward-compatible aliases during migration.
    @PostMapping("/estimates")
    @PreAuthorize("hasAuthority('PERM_POS_SALE')")
    @Deprecated
    public SaleDtos.SaleResponse createEstimate(@Valid @RequestBody SaleDtos.SaleCreateRequest request) {
        return saleService.createEstimate(request);
    }

    @GetMapping("/estimates")
    @PreAuthorize("hasAuthority('PERM_POS_SALE')")
    @Deprecated
    public List<SaleDtos.SaleResponse> listEstimates(
            @RequestParam(required = false) String status) {
        return saleService.listEstimates(status);
    }

    @PostMapping("/{id}/send-estimate")
    @PreAuthorize("hasAuthority('PERM_POS_SALE')")
    @Deprecated
    public SaleDtos.SaleResponse sendEstimate(@PathVariable Long id) {
        return saleService.sendEstimate(id);
    }

    @PostMapping("/{id}/accept-estimate")
    @PreAuthorize("hasAuthority('PERM_POS_SALE')")
    @Deprecated
    public SaleDtos.SaleResponse acceptEstimate(@PathVariable Long id) {
        return saleService.acceptEstimate(id);
    }

    @PostMapping("/{id}/decline-estimate")
    @PreAuthorize("hasAuthority('PERM_POS_SALE')")
    @Deprecated
    public SaleDtos.SaleResponse declineEstimate(@PathVariable Long id,
            @Valid @RequestBody SaleDtos.DeclineEstimateRequest request) {
        return saleService.declineEstimate(id, request.getReason());
    }

    @PostMapping("/{id}/convert-from-estimate")
    @PreAuthorize("hasAuthority('PERM_POS_SALE')")
    @Deprecated
    public SaleDtos.SaleResponse convertEstimateToSale(@PathVariable Long id) {
        return saleService.convertEstimateToSale(id);
    }

    @GetMapping(value = "/{id}/estimate.pdf", produces = MediaType.APPLICATION_PDF_VALUE)
    @PreAuthorize("hasAuthority('PERM_POS_SALE')")
    @Deprecated
    public byte[] estimatePdf(@PathVariable Long id) {
        return saleService.estimatePdf(id);
    }
}
