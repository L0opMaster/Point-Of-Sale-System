package com.kaknnea.pos.controller;

import com.kaknnea.pos.dto.DiningSessionDtos;
import com.kaknnea.pos.dto.KitchenTicketDtos;
import com.kaknnea.pos.dto.SaleDtos;
import com.kaknnea.pos.service.DiningSessionService;
import com.kaknnea.pos.service.SaleService;
import jakarta.validation.Valid;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

import java.util.List;

/**
 * Staff-only read/close/pay API for a table's dining session — see
 * DiningSessionService's doc comment for scope. Sessions themselves are
 * opened implicitly (by HeldTicketService/QrOrderService/SaleService when a
 * Sale is attached to a table), never via a POST here.
 */
@RestController
@RequestMapping("/api/pos/dining-sessions")
public class DiningSessionController {
    // Each guard accepts the new granular permission (V192 / Step 3) OR the legacy one, so the other apps keep working.
    /** Reading a table's bill / the open bills: the table bill belongs to Held Tickets, the Register and table management. */
    private static final String VIEW = "hasAnyAuthority('PERM_DINING_TICKETS_VIEW', 'PERM_POS_REGISTER_VIEW', 'PERM_DINING_TABLES_VIEW', "
            + "'PERM_DINING_SESSION_VIEW')";
    private static final String MOVE = "hasAnyAuthority('PERM_DINING_TICKETS_MOVE')";
    private static final String CLOSE = "hasAnyAuthority('PERM_DINING_TICKETS_CLOSE_SESSION')";
    /** Same gate as the single-sale {@code POST /api/pos/sales/{id}/pay} - paying the whole bill is the same cashier action, just at the session level. */
    private static final String PAY = "hasAnyAuthority('PERM_POS_REGISTER_PAY')";
    /**
     * Same gate as the single-sale {@code POST /api/pos/sales/{id}/credit} - converting the whole bill to debt is the same cashier action, just at the
     * session level. It once admitted every till user, which let a user without Pay Later put a table on credit.
     */
    private static final String CREDIT = "hasAnyAuthority('PERM_POS_REGISTER_PAY_LATER')";
    /** Same gate as the existing single-sale {@code POST /api/pos/sales/{id}/kitchen-ticket}. */
    private static final String SEND_TO_KITCHEN = "hasAnyAuthority('PERM_DINING_KITCHEN_SEND')";

    private final DiningSessionService diningSessionService;
    private final SaleService saleService;

    public DiningSessionController(DiningSessionService diningSessionService, SaleService saleService) {
        this.diningSessionService = diningSessionService;
        this.saleService = saleService;
    }

    /** The active (OPEN) session for a table, with its orders — null if the table has none right now. */
    @GetMapping("/active")
    @PreAuthorize(VIEW)
    public DiningSessionDtos.DiningSessionResponse active(@RequestParam Long tableId) {
        return diningSessionService.getActiveSessionResponse(tableId);
    }

    /**
     * Every table's open bill that's actually eligible for payment right
     * now (OPEN, balance due &gt; 0) — the candidate list for the POS's
     * multi-table selection picker ("Table 5, 6, 8, 10…") feeding
     * {@link #payCombined}.
     */
    @GetMapping("/open")
    @PreAuthorize(VIEW)
    public List<DiningSessionDtos.DiningSessionResponse> openBills(@RequestParam(required = false) Long storeId) {
        return diningSessionService.listEligibleOpenBills(storeId);
    }

    @GetMapping("/{id}")
    @PreAuthorize(VIEW)
    public DiningSessionDtos.DiningSessionResponse getById(@PathVariable Long id) {
        return diningSessionService.getResponseById(id);
    }

    /**
     * Moves this session's whole open tab to another, free table — see
     * {@link DiningSessionService#moveTable}.
     */
    @PostMapping("/{id}/move-table")
    @PreAuthorize(MOVE)
    public DiningSessionDtos.DiningSessionResponse moveTable(
            @PathVariable Long id, @Valid @RequestBody DiningSessionDtos.MoveTableRequest request) {
        return diningSessionService.moveTable(id, request.getTargetTableId());
    }

    @PostMapping("/{id}/close")
    @PreAuthorize(CLOSE)
    public DiningSessionDtos.DiningSessionResponse close(@PathVariable Long id) {
        return diningSessionService.closeSession(id);
    }

    /**
     * Pays this session's whole open bill in one shot and closes it — see
     * {@link SaleService#payDiningSessionBill} for the settlement/receipt
     * logic. Same request shape as {@code POST /api/pos/sales/{id}/pay}
     * ({@code {"payments":[{"method":"CASH","amount":11.50}]}}), so every
     * existing payment method keeps working unchanged; the difference is
     * this settles every unpaid order on the table's tab together and
     * returns the one consolidated receipt for it, instead of one Sale.
     */
    @PostMapping("/{id}/pay")
    @PreAuthorize(PAY)
    public DiningSessionDtos.BillReceiptResponse pay(
            @PathVariable Long id,
            @Valid @RequestBody SaleDtos.PayRequest request,
            @RequestHeader(value = "Idempotency-Key", required = false) String idempotencyKey) {
        if (idempotencyKey != null && !idempotencyKey.isBlank()
                && (request.getClientRef() == null || request.getClientRef().isBlank())) {
            request.setClientRef(idempotencyKey.trim());
        }
        return saleService.payDiningSessionBill(id, request);
    }

    /**
     * Pays several tables' open bills together under one combined payment —
     * "Table 5, 6, 8, and 10 all get settled at once." See
     * {@link SaleService#payCombinedDiningSessionBills} for the settlement/
     * receipt logic: every table stays its own session/orders (never
     * merged), only unpaid/open bills (from {@link #openBills}) can be
     * included, and the whole request is all-or-nothing.
     */
    /**
     * What paying these tables' bills would cost with a reward redeemed —
     * read-only. The reward comes off the price before tax, so the total is
     * not simply "bill minus the reward's value"; the POS asks here instead of
     * working it out itself, so the amount it asks the customer for is the one
     * the backend will then record. See {@code SaleService#previewBill}.
     */
    @PostMapping("/bill-preview")
    @PreAuthorize(PAY)
    public DiningSessionDtos.BillPreviewResponse previewBill(
            @Valid @RequestBody DiningSessionDtos.BillPreviewRequest request) {
        return saleService.previewBill(request);
    }

    @PostMapping("/pay-combined")
    @PreAuthorize(PAY)
    public DiningSessionDtos.CombinedBillReceiptResponse payCombined(
            @Valid @RequestBody DiningSessionDtos.CombinedBillPayRequest request,
            @RequestHeader(value = "Idempotency-Key", required = false) String idempotencyKey) {
        if (idempotencyKey != null && !idempotencyKey.isBlank()
                && (request.getClientRef() == null || request.getClientRef().isBlank())) {
            request.setClientRef(idempotencyKey.trim());
        }
        return saleService.payCombinedDiningSessionBills(request);
    }

    /**
     * Converts several tables' open bills to ONE customer's combined debt
     * at once — the combined-bill counterpart of {@link #credit}. See
     * {@link SaleService#creditCombinedDiningSessionBills} for the
     * settlement logic: same "never merges the underlying tables, all-or-
     * nothing" contract as {@link #payCombined}, but for the debt path — a
     * customer is always required here, unlike {@link #payCombined}.
     */
    @PostMapping("/credit-combined")
    @PreAuthorize(CREDIT)
    public DiningSessionDtos.CombinedBillCreditReceiptResponse creditCombined(
            @Valid @RequestBody DiningSessionDtos.CombinedBillCreditRequest request) {
        return saleService.creditCombinedDiningSessionBills(request);
    }

    /**
     * Converts this session's whole open bill to customer debt/credit and
     * closes it — see {@link SaleService#creditDiningSessionBill} for the
     * settlement logic. Same eligibility rule as {@link #pay} (OPEN, no
     * pending-review order, positive balance due), so a bill already closed
     * by a payment or an earlier credit conversion is rejected here too.
     */
    @PostMapping("/{id}/credit")
    @PreAuthorize(CREDIT)
    public DiningSessionDtos.CreditReceiptResponse credit(@PathVariable Long id,
            @Valid @RequestBody DiningSessionDtos.SessionCreditRequest request) {
        return saleService.creditDiningSessionBill(id, request);
    }

    /**
     * Sends every currently-unsent order in this session to the kitchen —
     * see {@link DiningSessionService#sendUnsentOrdersToKitchen}. Operates
     * at the order (Sale) level: an order that already has a kitchen
     * ticket is never resent, so this is safe to call repeatedly (e.g. a
     * double-tap) and safe to call after the waiter app already sent some
     * of the session's orders — only the ones still unsent go out. Returns
     * the tickets actually created by this call (empty if nothing was
     * unsent).
     */
    @PostMapping("/{id}/send-to-kitchen")
    @PreAuthorize(SEND_TO_KITCHEN)
    public List<KitchenTicketDtos.KitchenTicketResponse> sendToKitchen(@PathVariable Long id) {
        return diningSessionService.sendUnsentOrdersToKitchen(id);
    }
}
