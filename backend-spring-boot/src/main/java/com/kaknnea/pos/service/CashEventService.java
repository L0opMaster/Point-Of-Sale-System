package com.kaknnea.pos.service;

import com.kaknnea.pos.domain.CashEvent;
import com.kaknnea.pos.domain.Sale;
import com.kaknnea.pos.domain.Shift;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.dto.CashEventDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.CashEventRepository;
import com.kaknnea.pos.repository.SaleRepository;
import com.kaknnea.pos.repository.ShiftRepository;
import com.kaknnea.pos.repository.UserRepository;
import com.kaknnea.pos.util.SecurityUtil;
import org.springframework.data.domain.PageRequest;
import org.springframework.data.domain.Sort;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.math.BigDecimal;
import java.time.Instant;
import java.util.List;
import java.util.stream.Collectors;

@Service
public class CashEventService {
    private final CashEventRepository cashEventRepository;
    private final ShiftRepository shiftRepository;
    private final SaleRepository saleRepository;
    private final UserRepository userRepository;
    private final AuditService auditService;

    /** Roles-release policy (optional so hand-built instances keep working without it). */
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private PolicyGate policyGate;
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private SecurityPolicyService securityPolicy;
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private ApprovalService approvalService;

    public CashEventService(
            CashEventRepository cashEventRepository,
            ShiftRepository shiftRepository,
            SaleRepository saleRepository,
            UserRepository userRepository,
            AuditService auditService) {
        this.cashEventRepository = cashEventRepository;
        this.shiftRepository = shiftRepository;
        this.saleRepository = saleRepository;
        this.userRepository = userRepository;
        this.auditService = auditService;
    }

    /** Page size for {@link #listByShift(Long, Integer, Integer)} when the caller sends a page but no size. */
    private static final int SHIFT_EVENTS_DEFAULT_PAGE_SIZE = 20;
    /**
     * Upper bound for one page of a shift's cash events. Generous on purpose,
     * matching the other paged shift/catalog lists, so a client that re-fetches
     * everything it has scrolled through in one request still fits.
     */
    private static final int SHIFT_EVENTS_MAX_PAGE_SIZE = 500;

    public List<CashEventDtos.CashEventResponse> listByShift(Long shiftId) {
        return listByShift(shiftId, null, null);
    }

    /**
     * A shift's cash events, optionally one page at a time (the shift screen
     * loads a first page and fetches more as the cashier scrolls).
     *
     * With neither {@code page} nor {@code size} this is the WHOLE shift's
     * events, exactly as before — {@link #listByShift(Long)}'s other callers
     * rely on that. With either, the same events come back in the same
     * newest-first order, sliced. {@code id} is the tie-break so two events
     * with the same {@code createdAt} can't swap places between requests and
     * get skipped or shown twice across pages. A page past the end is simply
     * empty; the response is a plain list, so a short page (fewer than
     * {@code size}) is how the client knows it reached the end.
     */
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private com.kaknnea.pos.security.StoreAccessService storeAccess;

    @Transactional(readOnly = true)
    public List<CashEventDtos.CashEventResponse> listByShift(Long shiftId, Integer page, Integer size) {
        Shift shift = shiftRepository.findById(shiftId).orElseThrow(() -> new ApiException("Shift not found"));
        requireShiftStoreAccess(shift);
        List<CashEvent> events;
        if (page == null && size == null) {
            events = cashEventRepository.findByShiftIdOrderByCreatedAtDesc(shiftId);
        } else {
            int safeSize = Math.min(Math.max(size == null ? SHIFT_EVENTS_DEFAULT_PAGE_SIZE : size, 1),
                    SHIFT_EVENTS_MAX_PAGE_SIZE);
            int safePage = Math.max(page == null ? 0 : page, 0);
            events = cashEventRepository.findByShiftId(shiftId,
                    PageRequest.of(safePage, safeSize,
                            Sort.by(Sort.Order.desc("createdAt"), Sort.Order.desc("id"))))
                    .getContent();
        }
        return events.stream()
                .map(this::toResponse)
                .collect(Collectors.toList());
    }

    /**
     * Manual cash-drawer event types a cashier can record directly (see
     * {@link #create}) — SALE_CASH/REFUND_CASH/OPEN_SHIFT/CLOSE_SHIFT are
     * recorded only internally ({@link #recordInternal}, from the sale/
     * shift flows themselves), never through this public endpoint.
     * OPEN_DRAWER (a no-sale hardware drawer-open, always amount 0) is
     * manual too but never affects the expected-cash sum either way.
     */
    private static final java.util.Set<String> MANUAL_EVENT_TYPES =
            java.util.Set.of("CASH_IN", "CASH_OUT", "PAID_IN", "PAID_OUT", "OPEN_DRAWER");

    /** CASH_OUT/PAID_OUT represent money LEAVING the drawer, so they must be negative for {@link ShiftService#close}'s expected-cash sum to subtract them — same convention REFUND_CASH already uses (see SaleService#refund). */
    private static final java.util.Set<String> OUTFLOW_EVENT_TYPES = java.util.Set.of("CASH_OUT", "PAID_OUT");

    /**
     * The right a manual cash event needs, by its TYPE: cash in / paid in -> SHIFTS_CASH_IN, cash out / paid out -> SHIFTS_CASH_OUT, a no-sale
     * drawer open -> SHIFTS_CASH_OPEN_DRAWER. The legacy CASH_EVENT still opens all three. Only the type decides: the endpoint
     * itself admits anyone who holds ANY of these (see ShiftController#createCashEvent).
     */
    static java.util.List<String> rightFor(String type) {
        return switch (type) {
            case "CASH_IN", "PAID_IN" -> ShiftPermissions.CASH_IN;
            case "CASH_OUT", "PAID_OUT" -> ShiftPermissions.CASH_OUT;
            case "OPEN_DRAWER" -> ShiftPermissions.CASH_OPEN_DRAWER;
            default -> throw new ApiException("Unsupported cash event type: " + type);
        };
    }

    @Transactional
    public CashEventDtos.CashEventResponse create(Long shiftId, CashEventDtos.CashEventRequest request) {
        // the type decides which right is needed, so it is read (and the right checked) before anything else is looked at
        String type = request.getType().trim().toUpperCase();
        if (!MANUAL_EVENT_TYPES.contains(type)) {
            throw new ApiException("Unsupported cash event type: " + type);
        }
        if (!ShiftPermissions.callerHoldsAny(rightFor(type))) {
            throw new org.springframework.security.access.AccessDeniedException("You are not allowed to record a " + type + " cash event");
        }
        Shift shift = shiftRepository.findById(shiftId).orElseThrow(() -> new ApiException("Shift not found"));
        requireShiftStoreAccess(shift);
        requireOpen(shift);
        User actor = userRepository.findByEmail(SecurityUtil.currentUsername()).orElse(null);
        boolean ownShift = actor != null && shift.getOpenedBy() != null && shift.getOpenedBy().getId().equals(actor.getId());
        if (!ownShift && !ShiftResolver.canManageAnyShift()) {
            throw new org.springframework.security.access.AccessDeniedException(
                    "Only the cashier who opened this shift, or a manager, may record cash events on it");
        }

        // Normalize the sign server-side regardless of what the client sent
        // (a cashier always types a plain positive number for either
        // direction — see shift_screen.dart's single amount field) so a
        // future caller can't reintroduce the sign bug this class fixed:
        // CASH_OUT/PAID_OUT silently inflating expected cash instead of
        // reducing it.
        BigDecimal amount = "OPEN_DRAWER".equals(type) ? BigDecimal.ZERO : request.getAmount().abs();
        applyCashPolicy(shift, type, amount, request);
        if (OUTFLOW_EVENT_TYPES.contains(type)) {
            amount = amount.negate();
        }

        CashEvent event = new CashEvent();
        event.setShift(shift);
        event.setType(type);
        event.setAmount(amount);
        event.setReason(request.getReason());
        event.setCreatedAt(Instant.now());
        event.setUser(actor);

        if (request.getSaleId() != null) {
            Sale sale = saleRepository.findById(request.getSaleId())
                    .orElseThrow(() -> new ApiException("Sale not found"));
            event.setSale(sale);
        }

        CashEvent saved = cashEventRepository.save(event);
        if (approvalService != null && request.getApprovalToken() != null) {
            // links a used large-cash-out approval to this event (a token that was not needed or not used matches nothing)
            approvalService.attachCashEvent(request.getApprovalToken(), shift.getId(), saved.getId());
        }
        auditService.log(actor, "CASH_EVENT", "CashEvent", String.valueOf(saved.getId()), null, saved);
        return toResponse(saved);
    }

    private void requireShiftStoreAccess(Shift shift) {
        Long storeId = shift.getStore() != null ? shift.getStore().getId()
                : (shift.getRegister() != null && shift.getRegister().getStore() != null
                        ? shift.getRegister().getStore().getId() : null);
        if (storeAccess != null && storeId != null) {
            storeAccess.requireStoreAccess(storeId);
        }
    }

    /**
     * Cash in/out is open to a till user WITH a reason; money leaving the drawer above the configured limit also needs a
     * manager's approval (SHIFTS_CASH_OUT_OVER_LIMIT holders need none). Every event is audit-logged by {@link #create} either way.
     */
    private void applyCashPolicy(Shift shift, String type, BigDecimal absAmount, CashEventDtos.CashEventRequest request) {
        if (policyGate == null || securityPolicy == null) {
            return;
        }
        Long storeId = shift.getStore() != null ? shift.getStore().getId() : null;
        if (request.getReason() == null || request.getReason().isBlank()) {
            if (policyGate.enforcing()) {
                throw new ApiException("A reason is required for a cash event");
            }
            policyGate.logViolation(PolicyGate.Rule.CASH_EVENT_NO_REASON, storeId, request.getSaleId(), absAmount, type + " without a reason");
        }
        if (OUTFLOW_EVENT_TYPES.contains(type) && absAmount.compareTo(securityPolicy.cashEventLimit(storeId)) > 0) {
            policyGate.require(PolicyGate.Rule.CASH_OVER_LIMIT,
                    request.getApprovalToken() == null ? null : java.util.List.of(request.getApprovalToken()),
                    shift.getId(), absAmount, storeId, request.getSaleId(),
                    type + " above limit " + securityPolicy.cashEventLimit(storeId).toPlainString());
        }
    }

    /** System-recorded events that move physical cash (see ShiftCashService). */
    private static final java.util.Set<String> DRAWER_MOVEMENT_TYPES =
            java.util.Set.of("SALE_CASH", "CASH_REPAYMENT", "REFUND_CASH");

    /**
     * The shift must be OPEN right now. The status is read under the shift's row lock (not from the possibly
     * stale copy in hand): a close/approve that is deciding the shift holds that lock, so a payment racing it
     * either lands before the close counts the drawer or is refused after - never in between.
     */
    private void requireOpen(Shift shift) {
        String current = shift.getId() == null ? shift.getStatus() : shiftRepository.lockStatusById(shift.getId());
        if (!"OPEN".equals(current)) {
            throw new ApiException("Shift #" + shift.getId() + " is " + current
                    + " and cannot take cash movements");
        }
    }

    @Transactional
    public void recordInternal(
            Shift shift,
            String type,
            java.math.BigDecimal amount,
            String reason,
            Sale sale,
            User actor) {
        if (shift == null || type == null || type.isBlank()) {
            return;
        }
        // A drawer movement may only land on an OPEN shift: a closed shift's cash is final, and a
        // PENDING_APPROVAL shift's register is locked until a manager decides.
        if (DRAWER_MOVEMENT_TYPES.contains(type.trim().toUpperCase())) {
            requireOpen(shift);
        }

        CashEvent event = new CashEvent();
        event.setShift(shift);
        event.setType(type.trim().toUpperCase());
        event.setAmount(amount == null ? java.math.BigDecimal.ZERO : amount);
        event.setReason(reason);
        event.setSale(sale);
        event.setUser(actor);
        event.setCreatedAt(Instant.now());

        CashEvent saved = cashEventRepository.save(event);
        auditService.log(actor, "CASH_EVENT_INTERNAL", "CashEvent", String.valueOf(saved.getId()), null, saved);
    }

    private CashEventDtos.CashEventResponse toResponse(CashEvent event) {
        CashEventDtos.CashEventResponse response = new CashEventDtos.CashEventResponse();
        response.setId(event.getId());
        response.setShiftId(event.getShift() != null ? event.getShift().getId() : null);
        response.setType(event.getType());
        response.setAmount(event.getAmount());
        response.setReason(event.getReason());
        response.setSaleId(event.getSale() != null ? event.getSale().getId() : null);
        response.setCreatedAt(event.getCreatedAt());
        response.setUserId(event.getUser() != null ? event.getUser().getId() : null);
        return response;
    }
}
