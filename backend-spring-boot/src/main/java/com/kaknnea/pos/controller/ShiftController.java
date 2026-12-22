package com.kaknnea.pos.controller;

import com.kaknnea.pos.dto.CashEventDtos;
import com.kaknnea.pos.security.AuthConstants;
import com.kaknnea.pos.dto.ShiftDtos;
import com.kaknnea.pos.service.CashEventService;
import com.kaknnea.pos.service.ShiftService;
import jakarta.validation.Valid;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;

import java.util.List;

@RestController
@RequestMapping("/api/shifts")
public class ShiftController {
    // Each endpoint accepts the granular permission (V193), plus the per-event SHIFT_OPEN / SHIFT_CLOSE names that are still listed.
    private static final String HISTORY = "hasAnyAuthority('PERM_SHIFTS_HISTORY_VIEW')";
    private static final String OPEN = "hasAnyAuthority('PERM_SHIFTS_CURRENT_OPEN', 'PERM_SHIFT_OPEN')";
    /** Closing one's own shift; closing ANOTHER cashier's is the force-close right, the same endpoint (ShiftService#close tells them apart). */
    private static final String CLOSE = "hasAnyAuthority('PERM_SHIFTS_CURRENT_CLOSE', 'PERM_SHIFTS_CURRENT_FORCE_CLOSE', 'PERM_SHIFT_CLOSE')";
    private static final String VARIANCE = "hasAnyAuthority('PERM_SHIFTS_VARIANCE_APPROVE')";
    /** The register's shift is read by the Register and the payment screens as well as the shift screen. */
    private static final String CURRENT_READ = "hasAnyAuthority('PERM_POS_REGISTER_VIEW', 'PERM_POS_REGISTER_SELL', 'PERM_POS_REGISTER_PAY', "
            + "'PERM_SHIFTS_CURRENT_VIEW', 'PERM_SHIFTS_CASH_VIEW', " + AuthConstants.ANY_POS_REGISTER_AUTHORITIES + ", 'PERM_SHIFT_OPEN', 'PERM_SHIFT_CLOSE')";
    private static final String ACTIVE_READ = "hasAnyAuthority('PERM_POS_REGISTER_VIEW', 'PERM_POS_REGISTER_SELL', 'PERM_POS_REGISTER_PAY', "
            + "'PERM_SHIFTS_CURRENT_VIEW', 'PERM_SHIFTS_CASH_VIEW', "
            + AuthConstants.ANY_POS_REGISTER_AUTHORITIES
            + ", 'PERM_SHIFT_OPEN', 'PERM_SHIFT_CLOSE')";
    private static final String CASH_LIST = "hasAnyAuthority('PERM_SHIFTS_CASH_VIEW', 'PERM_SHIFTS_CURRENT_VIEW', "
            + AuthConstants.ANY_POS_REGISTER_AUTHORITIES
            + ")";
    /**
     * Recording a cash event: the endpoint admits anyone who holds ANY of the cash rights; WHICH right is needed is decided by the event's type in
     * CashEventService#create (cash in / paid in, cash out / paid out, open drawer), so a user who may take cash in cannot pay cash out.
     */
    private static final String CASH_CREATE = "hasAnyAuthority('PERM_SHIFTS_CASH_IN', 'PERM_SHIFTS_CASH_OUT', 'PERM_SHIFTS_CASH_OPEN_DRAWER', 'PERM_CASH_EVENT')";

    private final ShiftService shiftService;
    private final CashEventService cashEventService;

    public ShiftController(ShiftService shiftService, CashEventService cashEventService) {
        this.shiftService = shiftService;
        this.cashEventService = cashEventService;
    }

    @GetMapping
    @PreAuthorize(HISTORY)
    public Object list(@RequestParam(required = false) Long storeId,
                       @RequestParam(required = false) Integer page,
                       @RequestParam(defaultValue = "25") int size) {
        List<ShiftDtos.ShiftResponse> all = shiftService.list(storeId);
        return page != null ? com.kaknnea.pos.dto.PageResponse.slice(all, page, size) : all;
    }

    @GetMapping("/current")
    @PreAuthorize(CURRENT_READ)
    public ShiftDtos.ShiftResponse getCurrentShift() {
        return shiftService.getCurrentShift();
    }

    @GetMapping("/history")
    @PreAuthorize(HISTORY)
    public Object history(@RequestParam(required = false) Long storeId,
                          @RequestParam(required = false) Integer page,
                          @RequestParam(defaultValue = "25") int size) {
        List<ShiftDtos.ShiftResponse> all = shiftService.list(storeId);
        return page != null ? com.kaknnea.pos.dto.PageResponse.slice(all, page, size) : all;
    }

    @PostMapping("/open")
    @PreAuthorize(OPEN)
    public ShiftDtos.ShiftResponse open(
            @RequestHeader(value = "Idempotency-Key", required = false) String idempotencyKey,
            @Valid @RequestBody ShiftDtos.OpenShiftRequest request) {
        if ((request.getClientRef() == null || request.getClientRef().isBlank())
                && idempotencyKey != null && !idempotencyKey.isBlank()) {
            request.setClientRef(idempotencyKey.trim());
        }
        return shiftService.open(request);
    }

    @PostMapping("/{id}/close")
    @PreAuthorize(CLOSE)
    public ShiftDtos.ShiftResponse close(@PathVariable Long id,
            @Valid @RequestBody ShiftDtos.CloseShiftRequest request) {
        return shiftService.close(id, request);
    }

    @GetMapping("/{id}/close-precheck")
    @PreAuthorize(CLOSE)
    public ShiftDtos.ShiftClosePrecheckResponse closePrecheck(@PathVariable Long id,
            @RequestParam(required = false) java.math.BigDecimal closingCash) {
        return shiftService.precheckClose(id, closingCash);
    }

    /** The caller's OPEN shift, else the register's PENDING_APPROVAL one, else null. */
    @GetMapping("/active")
    @PreAuthorize(ACTIVE_READ)
    public ShiftDtos.ShiftResponse getActiveShift() {
        return shiftService.getActiveShift();
    }

    /** Shifts waiting for a manager's decision (oldest first). */
    @GetMapping("/pending-approval")
    @PreAuthorize(VARIANCE)
    public List<ShiftDtos.ShiftResponse> pendingApproval(@RequestParam(required = false) Long storeId) {
        return shiftService.listPendingApproval(storeId);
    }

    @PostMapping("/{id}/reject-variance")
    @PreAuthorize(VARIANCE)
    public ShiftDtos.ShiftResponse rejectVariance(@PathVariable Long id,
            @Valid @RequestBody ShiftDtos.RejectVarianceRequest request) {
        return shiftService.rejectVariance(id, request);
    }

    @PostMapping("/{id}/approve-variance")
    @PreAuthorize(VARIANCE)
    public ShiftDtos.ShiftResponse approveVariance(@PathVariable Long id,
            @Valid @RequestBody ShiftDtos.ApproveVarianceRequest request) {
        return shiftService.approveVariance(id, request);
    }

    @GetMapping("/{id}/cash-events")
    @PreAuthorize(CASH_LIST)
    public List<CashEventDtos.CashEventResponse> listCashEvents(@PathVariable Long id,
            @RequestParam(required = false) Integer page,
            @RequestParam(required = false) Integer size) {
        // No page/size → the whole shift (unchanged); with either → one page.
        return cashEventService.listByShift(id, page, size);
    }

    @PostMapping("/{id}/cash-events")
    @PreAuthorize(CASH_CREATE)
    public CashEventDtos.CashEventResponse createCashEvent(
            @PathVariable Long id,
            @Valid @RequestBody CashEventDtos.CashEventRequest request) {
        return cashEventService.create(id, request);
    }
}
