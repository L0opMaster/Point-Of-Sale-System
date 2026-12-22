package com.kaknnea.pos.service;

import com.kaknnea.pos.domain.Register;
import com.kaknnea.pos.domain.Shift;
import com.kaknnea.pos.domain.Sale;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.dto.ShiftDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.CashEventRepository;
import com.kaknnea.pos.repository.SaleRepository;
import com.kaknnea.pos.repository.ShiftRepository;
import com.kaknnea.pos.repository.StoreRepository;
import com.kaknnea.pos.repository.UserRepository;
import com.kaknnea.pos.util.SecurityUtil;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.security.access.AccessDeniedException;
import com.kaknnea.pos.security.StoreAccessService;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.math.BigDecimal;
import java.math.RoundingMode;
import java.time.Instant;
import java.util.ArrayList;
import java.util.List;
import java.util.stream.Collectors;

@Service
public class ShiftService {
    private static final BigDecimal VARIANCE_THRESHOLD = new BigDecimal("10.00");

    private final ShiftRepository shiftRepository;
    private final UserRepository userRepository;
    private final StoreRepository storeRepository;
    private final CashEventRepository cashEventRepository;
    private final SaleRepository saleRepository;
    private final AuditService auditService;
    private final CashEventService cashEventService;
    private final PasswordEncoder passwordEncoder;
    private final RegisterService registerService;
    private final ShiftCashService shiftCashService;
    private final ZReportService zReportService;
    private final StoreAccessService storeAccess;
    private final StoreScopeGuard storeScope;
    private final com.kaknnea.pos.security.AuthorityService authorityService;

    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private PlatformSecurityPolicyService platformSecurityPolicyService;

    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private com.kaknnea.pos.repository.UserStoreRepository userStoreRepository;
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private org.springframework.transaction.PlatformTransactionManager transactionManager;

    public ShiftService(ShiftRepository shiftRepository, UserRepository userRepository,
            StoreRepository storeRepository, CashEventRepository cashEventRepository, SaleRepository saleRepository, AuditService auditService,
            CashEventService cashEventService,
            PasswordEncoder passwordEncoder,
            RegisterService registerService,
            ShiftCashService shiftCashService,
            ZReportService zReportService,
            StoreAccessService storeAccess,
            StoreScopeGuard storeScope,
            com.kaknnea.pos.security.AuthorityService authorityService) {
        this.storeScope = storeScope;
        this.authorityService = authorityService;
        this.shiftRepository = shiftRepository;
        this.userRepository = userRepository;
        this.storeRepository = storeRepository;
        this.cashEventRepository = cashEventRepository;
        this.saleRepository = saleRepository;
        this.auditService = auditService;
        this.cashEventService = cashEventService;
        this.passwordEncoder = passwordEncoder;
        this.registerService = registerService;
        this.shiftCashService = shiftCashService;
        this.zReportService = zReportService;
        this.storeAccess = storeAccess;
    }

    /** A shift's own store, else its register's store (a shift opened before shifts carried a store), else null. */
    private static Long storeIdOfShift(Shift shift) {
        if (shift.getStore() != null) {
            return shift.getStore().getId();
        }
        return shift.getRegister() != null && shift.getRegister().getStore() != null ? shift.getRegister().getStore().getId() : null;
    }

    @Transactional(readOnly = true)
    public List<ShiftDtos.ShiftResponse> list(Long storeFilter) {
        // the caller's stores by default (AUDIT: everything, the excess logged); owner / all-stores may filter or see all
        StoreScopeGuard.ListScope scope = storeScope.listScope(storeFilter, "shift");
        StoreScopeGuard.QueryScope qs = storeScope.queryScope(scope);
        List<Shift> rows = shiftRepository.findScoped(qs.restrict(), qs.storeIds(), qs.includeUnassigned());
        return storeScope.filterRows(scope, rows, ShiftService::storeIdOfShift)
                .stream().map(this::toResponse).collect(Collectors.toList());
    }

    @Transactional(readOnly = true)
    public ShiftDtos.ShiftResponse getCurrentShift() {
        User actor = userRepository.findByEmail(SecurityUtil.currentUsername()).orElseThrow();
        // The caller's OPEN shift for the register named by X-Register-Id, or scoped by storeId / device store.
        // Never "the newest shift of any store": ambiguity yields null instead of a guess.
        Shift current = ShiftResolver.resolveReceivingShift(shiftRepository, actor, resolveLookupStoreId(), false);
        return current == null ? null : toResponse(current);
    }

    @Transactional
    public ShiftDtos.ShiftResponse open(ShiftDtos.OpenShiftRequest request) {
        User actor = userRepository.findByEmail(SecurityUtil.currentUsername()).orElseThrow();
        // Same rule as every other register-sensitive call: a bound device that also sends an X-Register-Id
        // for a different register is refused here, before anything is written - the header is never
        // silently dropped in favour of the binding. (The header is not otherwise used to open a shift.)
        ShiftResolver.effectiveRegisterId();
        String clientRef = (request.getClientRef() != null && !request.getClientRef().trim().isEmpty())
                ? request.getClientRef().trim()
                : null;
        if (clientRef != null) {
            if (clientRef.length() > 64) {
                throw new ApiException("clientRef must be at most 64 characters");
            }
            var existingByRef = shiftRepository.findByClientRef(clientRef);
            if (existingByRef.isPresent()) {
                requireShiftStoreAccess(existingByRef.get());
                return toResponse(existingByRef.get());
            }
        }
        // The register comes from the device's binding; an explicit registerId may only repeat it (it is
        // otherwise for administrative use and for devices that are not bound yet).
        boolean requireBinding = platformSecurityPolicyService == null
                || platformSecurityPolicyService.isRequireDeviceRegisterBinding();
        Long bound = ShiftResolver.boundRegisterId();
        if (requireBinding && bound != null && request.getRegisterId() != null && !bound.equals(request.getRegisterId())) {
            throw new ApiException("This device is bound to a different register than the one requested");
        }
        Store store;
        Register register = null;
        if (bound != null && requireBinding) {
            request.setRegisterId(bound);
            store = resolveStore(request, actor);
            register = registerService.resolveForOpen(store, request.getRegisterId());
        } else if (request.getRegisterId() != null) {
            store = resolveStore(request, actor);
            register = registerService.resolveForOpen(store, request.getRegisterId());
        } else {
            if (requireBinding) {
                // An unbound device naming no register: nothing is guessed (no "only register", no auto-created MAIN).
                // A manager binds the device first. (An explicit registerId stays the administrative path.)
                throw new com.kaknnea.pos.exception.DeviceNotRegisteredException();
            }
            store = resolveStore(request, actor);
            Long storeId = store.getId();
            Shift alreadyOpen = shiftRepository.findByOpenedByIdAndStatus(actor.getId(), "OPEN").stream()
                    .filter(s -> storeId.equals(storeIdOfShift(s)))
                    .findFirst()
                    .orElse(null);
            if (alreadyOpen != null) {
                String regCode = alreadyOpen.getRegister() != null ? alreadyOpen.getRegister().getCode() : ("#" + alreadyOpen.getId());
                throw new ApiException("You already have an open shift on register " + regCode);
            }
            Shift pendingApproval = shiftRepository.findByOpenedByIdAndStatus(actor.getId(), "PENDING_APPROVAL").stream()
                    .filter(s -> storeId.equals(storeIdOfShift(s)))
                    .findFirst()
                    .orElse(null);
            if (pendingApproval != null) {
                String regCode = pendingApproval.getRegister() != null
                        ? pendingApproval.getRegister().getCode()
                        : ("#" + pendingApproval.getId());
                throw new ApiException("Your shift on register " + regCode + " is waiting for manager approval");
            }
            if (bound != null) {
                try {
                    Register candidate = registerService.resolveForOpen(store, bound);
                    if (shiftRepository.findByRegisterIdAndStatusIn(candidate.getId(), ShiftResolver.ACTIVE_STATUSES).isEmpty()) {
                        register = candidate;
                    }
                } catch (ApiException ignored) {
                    // Easy Mode: if a previously bound register is now inactive/other store/busy, fall back cleanly.
                }
            }
            if (register == null) {
                register = registerService.resolveOrProvisionDefaultForOpen(store);
            }
        }
        // A register has one drawer: one active (OPEN or PENDING_APPROVAL) shift at a time. The database also
        // enforces this (uk_shifts_active_register), so two simultaneous opens cannot both succeed.
        if (!shiftRepository.findByRegisterIdAndStatusIn(register.getId(), ShiftResolver.ACTIVE_STATUSES).isEmpty()) {
            throw new ApiException("Register " + register.getCode() + " already has an active shift"
                    + " (open, or waiting for manager approval)");
        }
        Shift shift = new Shift();
        shift.setOpenedBy(actor);
        shift.setStore(store);
        shift.setRegister(register);
        shift.setOpeningCash(request.getOpeningCash());
        shift.setStatus("OPEN");
        shift.setClientRef(clientRef);
        Shift saved;
        try {
            saved = shiftRepository.saveAndFlush(shift);
        } catch (DataIntegrityViolationException e) {
            if (clientRef != null) {
                ShiftDtos.ShiftResponse raced = findRacedShiftByClientRefInNewTx(clientRef);
                if (raced != null) {
                    return raced;
                }
            }
            throw new ApiException("Register " + register.getCode() + " already has an active shift");
        }
        cashEventService.recordInternal(
                saved,
                "OPEN_SHIFT",
                saved.getOpeningCash(),
                "Opening float",
                null,
                actor);
        return toResponse(saved);
    }

    private ShiftDtos.ShiftResponse findRacedShiftByClientRefInNewTx(String clientRef) {
        if (transactionManager != null) {
            var tx = new org.springframework.transaction.support.TransactionTemplate(transactionManager);
            tx.setPropagationBehavior(org.springframework.transaction.TransactionDefinition.PROPAGATION_REQUIRES_NEW);
            tx.setReadOnly(true);
            return tx.execute(status -> shiftRepository.findByClientRef(clientRef).map(existing -> {
                requireShiftStoreAccess(existing);
                return toResponse(existing);
            }).orElse(null));
        }
        return shiftRepository.findByClientRef(clientRef).map(existing -> {
            requireShiftStoreAccess(existing);
            return toResponse(existing);
        }).orElse(null);
    }

    @Transactional
    public ShiftDtos.ShiftResponse close(Long id, ShiftDtos.CloseShiftRequest request) {
        // Row lock first: a payment, a cash event, a manager's decision and this close take turns on the shift.
        Shift shift = shiftRepository.findByIdForUpdate(id).orElseThrow(() -> new ApiException("Shift not found"));
        requireShiftStoreAccess(shift);
        if (!"OPEN".equals(shift.getStatus())) {
            throw new ApiException("Shift not open");
        }
        User closer = userRepository.findByEmail(SecurityUtil.currentUsername()).orElseThrow();
        boolean ownShift = shift.getOpenedBy() != null && shift.getOpenedBy().getId().equals(closer.getId());
        if (!ownShift && !ShiftResolver.canManageAnyShift()) {
            throw new AccessDeniedException("Only the cashier who opened this shift, or a manager, can close it");
        }
        // Closing ANOTHER cashier's shift is a manager override, whatever the request says: the forceClose flag
        // is not consulted, so omitting it (or sending false) is not a way around the step-up. The manager
        // re-presents their own credentials and a reason, and the close is audited as SHIFT_FORCE_CLOSE. Nothing
        // else is relaxed - the shift is still locked, counted, varianced and audited the normal way. (The role
        // check above has already refused every caller who may not manage other cashiers' shifts.)
        boolean forceCloseOfOther = !ownShift;
        User forceApprover = null;
        if (forceCloseOfOther) {
            if (request.getManagerEmail() == null || request.getManagerEmail().isBlank()
                    || request.getManagerPassword() == null || request.getManagerPassword().isBlank()) {
                throw new ApiException("Closing another cashier's shift is a manager override: manager e-mail,"
                        + " manager password and a reason are required");
            }
            forceApprover = verifyManagerOverrideCredentials(request.getManagerEmail(), request.getManagerPassword());
            if (request.getOverrideReason() == null || request.getOverrideReason().isBlank()) {
                throw new ApiException("Override reason is required for force close");
            }
        }
        ShiftDtos.ShiftClosePrecheckResponse precheck = precheckClose(id);
        User approvedBy = null;
        if (precheck.getInProgressCount() > 0) {
            if (ShiftPermissions.callerHoldsAny(ShiftPermissions.FORCE_CLOSE)) {
                User actor = userRepository.findByEmail(SecurityUtil.currentUsername()).orElseThrow();
                approvedBy = actor;
                if (request.getOverrideReason() == null || request.getOverrideReason().isBlank()) {
                    request.setOverrideReason("Manager override for in-progress tickets");
                }
            } else {
                if (!Boolean.TRUE.equals(request.getForceClose())) {
                    throw new ApiException("Close blocked: resolve in-progress tickets first");
                }
                approvedBy = forceApprover != null ? forceApprover
                        : verifyManagerOverrideCredentials(request.getManagerEmail(), request.getManagerPassword());
                if (request.getOverrideReason() == null || request.getOverrideReason().isBlank()) {
                    throw new ApiException("Override reason is required for force close");
                }
            }
        }
        // One calculation for everyone: the signed cash-event ledger (see ShiftCashService).
        BigDecimal expected = shiftCashService.expectedCash(shift);
        BigDecimal variance = request.getClosingCash().subtract(expected).setScale(2, RoundingMode.HALF_UP);

        shift.setClosingCash(request.getClosingCash());
        shift.setExpectedCash(expected);
        shift.setVariance(variance);

        // Check variance threshold with Maker-Checker SoD (H-01):
        // Only OWNER (solo-operator store) may self-close with variance (explicitly audited with selfApproved=true);
        // MANAGER and CASHIER variances always route to PENDING_APPROVAL for a second approver.
        boolean selfApprovedVariance = false;
        if (variance.abs().compareTo(VARIANCE_THRESHOLD) > 0) {
            if (com.kaknnea.pos.util.RoleUtil.hasRole("OWNER")) {
                shift.setStatus("CLOSED");
                shift.setClosedAt(java.time.Instant.now());
                selfApprovedVariance = true;
            } else {
                shift.setStatus("PENDING_APPROVAL");
            }
        } else {
            // Variance acceptable, auto-close
            shift.setStatus("CLOSED");
            shift.setClosedAt(java.time.Instant.now());
        }

        User actor = userRepository.findByEmail(SecurityUtil.currentUsername()).orElseThrow();
        shift.setClosedBy(actor);
        if (selfApprovedVariance) {
            shift.setApprovedBy(actor);
            shift.setApprovedAt(shift.getClosedAt());
            auditService.log(actor, "SHIFT_VARIANCE_SELF_APPROVED", "Shift", String.valueOf(shift.getId()),
                    null,
                    java.util.Map.of(
                            "selfApproved", true,
                            "variance", variance,
                            "closingCash", request.getClosingCash(),
                            "expectedCash", expected));
        }
        if (forceCloseOfOther && approvedBy == null && "CLOSED".equals(shift.getStatus())) {
            approvedBy = forceApprover; // only a shift that really closed carries the force-close authorisation
            request.setOverrideReason(request.getOverrideReason().trim());
        }
        if (approvedBy != null) {
            shift.setApprovedBy(approvedBy);
            shift.setApprovalNote(request.getOverrideReason());
        }

        Shift saved = shiftRepository.save(shift);

        if (forceCloseOfOther) {
            // Distinguishes a force-close from the cashier's own close: who owned the shift, who closed it, whose
            // credentials authorised it, the figures the server worked out, and why. Not a cash movement.
            java.util.Map<String, Object> details = new java.util.LinkedHashMap<>();
            details.put("shiftId", saved.getId());
            details.put("openedBy", saved.getOpenedBy() == null ? null : saved.getOpenedBy().getFullName());
            details.put("forceClosedBy", actor.getFullName());
            details.put("authorisedBy", forceApprover.getFullName());
            details.put("closingCash", saved.getClosingCash());
            details.put("expectedCash", saved.getExpectedCash());
            details.put("variance", saved.getVariance());
            details.put("resultingStatus", saved.getStatus());
            details.put("reason", request.getOverrideReason().trim());
            auditService.log(actor, "SHIFT_FORCE_CLOSE", "Shift", String.valueOf(saved.getId()), null, details);
        }

        if ("CLOSED".equals(saved.getStatus())) {
            auditService.log(actor, "SHIFT_CLOSE", "Shift", String.valueOf(saved.getId()), null, saved);
            if (approvedBy != null && !approvedBy.getId().equals(actor.getId())) {
                auditService.log(
                        approvedBy,
                        "SHIFT_CLOSE_OVERRIDE",
                        "Shift",
                        String.valueOf(saved.getId()),
                        null,
                        "Override approved by manager. Reason: " + request.getOverrideReason());
            }
            cashEventService.recordInternal(
                    saved,
                    "CLOSE_SHIFT",
                    saved.getClosingCash(),
                    "Shift closed",
                    null,
                    actor);
            // The shift is final: freeze its Z Report in this same transaction (under the lock already held).
            String closePath = forceCloseOfOther ? "FORCE_CLOSE"
                    : (ShiftPermissions.callerHoldsAny(ShiftPermissions.VARIANCE_APPROVE)
                            || ShiftPermissions.callerHoldsAny(ShiftPermissions.FORCE_CLOSE)) ? "MANAGER_CLOSE" : "CASHIER_CLOSE";
            zReportService.finalizeShift(saved, new ZReportService.Finalization(
                    closePath,
                    forceCloseOfOther ? actor : null,
                    forceCloseOfOther ? forceApprover : null,
                    forceCloseOfOther ? request.getOverrideReason() : null,
                    VARIANCE_THRESHOLD,
                    precheck.getOpenHeldCount(),
                    precheck.getInProgressCount(),
                    precheck.getOutstandingCreditAmount()));
        } else {
            // The count is submitted: freeze the report figures NOW, in this same transaction, so the shift is never
            // pending without them. Approval will build the Z Report from this copy, not from live data.
            saved.setPendingZFigures(zReportService.capturePending(saved, VARIANCE_THRESHOLD,
                    precheck.getOpenHeldCount(), precheck.getInProgressCount(), precheck.getOutstandingCreditAmount()));
            shiftRepository.save(saved);
            auditService.log(actor, "SHIFT_CLOSE_PENDING", "Shift", String.valueOf(saved.getId()), null,
                    "Variance: " + variance + " exceeds threshold, pending manager approval");
        }

        return toResponse(saved);
    }

    public ShiftDtos.ShiftClosePrecheckResponse precheckClose(Long shiftId) {
        return precheckClose(shiftId, null);
    }

    /**
     * What closing would do. With a counted amount the server also answers expected cash, variance and whether a
     * manager must approve - so the screen never recomputes money itself.
     */
    public ShiftDtos.ShiftClosePrecheckResponse precheckClose(Long shiftId, BigDecimal closingCash) {
        Shift shift = shiftRepository.findById(shiftId).orElseThrow(() -> new ApiException("Shift not found"));
        requireShiftStoreAccess(shift);
        ShiftDtos.ShiftClosePrecheckResponse response = new ShiftDtos.ShiftClosePrecheckResponse();
        response.setShiftId(shift.getId());
        response.setVarianceThreshold(VARIANCE_THRESHOLD);
        // Blind Cash Count (C-05): never reveal expectedCash or variance while the shift is OPEN.
        boolean canSeeExpected = !"OPEN".equals(shift.getStatus())
                && (com.kaknnea.pos.util.RoleUtil.hasRole("OWNER") || ShiftPermissions.callerHoldsAny(ShiftPermissions.VARIANCE_APPROVE));
        if (closingCash != null && canSeeExpected) {
            BigDecimal expected = shiftCashService.expectedCash(shift);
            BigDecimal variance = closingCash.subtract(expected).setScale(2, RoundingMode.HALF_UP);
            response.setExpectedCash(expected);
            response.setClosingCash(closingCash);
            response.setVariance(variance);
            response.setRequiresApproval(variance.abs().compareTo(VARIANCE_THRESHOLD) > 0);
        }
        List<Sale> heldTickets = saleRepository.findHeldTicketsByShift(shiftId);
        List<Sale> inProgressTickets = saleRepository.findInProgressTicketsByShift(shiftId);
        BigDecimal outstandingCredit = saleRepository.outstandingCreditByShift(shiftId);
        response.setOpenHeldCount(heldTickets.size());
        response.setInProgressCount(inProgressTickets.size());
        response.setOutstandingCreditAmount(outstandingCredit == null ? BigDecimal.ZERO : outstandingCredit);
        response.setHeldTickets(heldTickets.stream().limit(10).map(this::toTicketBlocker).toList());
        response.setInProgressTickets(inProgressTickets.stream().limit(10).map(this::toTicketBlocker).toList());
        List<String> blockers = new ArrayList<>();
        if (!inProgressTickets.isEmpty()) {
            blockers.add("IN_PROGRESS_TICKETS");
        }
        if (response.getOutstandingCreditAmount().compareTo(BigDecimal.ZERO) > 0) {
            blockers.add("OUTSTANDING_CREDIT");
        }
        response.setBlockers(blockers);
        return response;
    }

    private ShiftDtos.TicketBlocker toTicketBlocker(Sale sale) {
        ShiftDtos.TicketBlocker blocker = new ShiftDtos.TicketBlocker();
        blocker.setSaleId(sale.getId());
        blocker.setSaleNumber(sale.getSaleNumber());
        blocker.setStatus(sale.getStatus());
        blocker.setCustomerName(resolveCustomerName(sale));
        blocker.setTotal(zeroIfNull(sale.getGrandTotal()));
        blocker.setPaidAmount(zeroIfNull(sale.getPaidAmount()));
        blocker.setBalanceDue(zeroIfNull(sale.getGrandTotal()).subtract(zeroIfNull(sale.getPaidAmount())));
        blocker.setCreatedAt(sale.getCreatedAt());
        return blocker;
    }

    private String resolveCustomerName(Sale sale) {
        if (sale.getCustomer() == null) {
            return "Walk-in";
        }
        if (sale.getCustomer().getDisplayName() != null && !sale.getCustomer().getDisplayName().isBlank()) {
            return sale.getCustomer().getDisplayName();
        }
        if (sale.getCustomer().getNameEn() != null && !sale.getCustomer().getNameEn().isBlank()) {
            return sale.getCustomer().getNameEn();
        }
        if (sale.getCustomer().getNameKm() != null && !sale.getCustomer().getNameKm().isBlank()) {
            return sale.getCustomer().getNameKm();
        }
        return "Customer #" + sale.getCustomer().getId();
    }

    @Transactional
    public ShiftDtos.ShiftResponse approveVariance(Long shiftId, ShiftDtos.ApproveVarianceRequest request) {
        Shift shift = shiftRepository.findByIdForUpdate(shiftId)
                .orElseThrow(() -> new ApiException("Shift not found"));
        requireShiftStoreAccess(shift);

        if (!"PENDING_APPROVAL".equals(shift.getStatus())) {
            throw new ApiException("Shift not pending approval");
        }
        User manager = verifyManagerCredentials(request.getManagerEmail(), request.getPassword());
        requireSecondApproverForShift(shift, manager);

        // Approve and close. The cashier's count, the expected cash, the variance and closed_by stay exactly as
        // the cashier closed them; the approval adds who decided, when and why.
        Instant now = Instant.now();
        shift.setStatus("CLOSED");
        shift.setClosedAt(now);
        shift.setApprovedBy(manager);
        shift.setApprovedAt(now);
        shift.setApprovalNote(request.getNote());

        Shift saved = shiftRepository.save(shift);
        // The lifecycle record a directly-closed shift gets at close time. It is not a cash movement and is
        // not part of the expected-cash sum.
        cashEventService.recordInternal(saved, "CLOSE_SHIFT", saved.getClosingCash(),
                "Shift closed after manager approval", null, manager);

        auditService.log(manager, "SHIFT_VARIANCE_APPROVED", "Shift",
                String.valueOf(shiftId), null,
                "Variance: " + shift.getVariance() + ", Note: " + request.getNote());

        // The pending count is now final: freeze the Z Report in this same transaction (under the lock held above).
        // The final report uses the figures frozen at the cashier's count. Only a shift that went pending before
        // those were captured has nothing stored, and then (and only then) the open items are read now.
        ShiftDtos.ShiftClosePrecheckResponse open = saved.getPendingZFigures() == null ? precheckClose(shiftId) : null;
        zReportService.finalizeShift(saved, new ZReportService.Finalization(
                "APPROVED_AFTER_PENDING", null, null, null, VARIANCE_THRESHOLD,
                open == null ? 0 : open.getOpenHeldCount(), open == null ? 0 : open.getInProgressCount(),
                open == null ? java.math.BigDecimal.ZERO : open.getOutstandingCreditAmount()));

        return toResponse(saved);
    }

    /**
     * A manager sends a pending count back: the shift reopens so the drawer can be recounted and closed again.
     * The rejected attempt is kept in the audit log (count, expected, variance, who closed it, who rejected it
     * and why) before the closing fields are cleared for the recount.
     */
    @Transactional
    public ShiftDtos.ShiftResponse rejectVariance(Long shiftId, ShiftDtos.RejectVarianceRequest request) {
        Shift shift = shiftRepository.findByIdForUpdate(shiftId)
                .orElseThrow(() -> new ApiException("Shift not found"));
        requireShiftStoreAccess(shift);
        if (!"PENDING_APPROVAL".equals(shift.getStatus())) {
            throw new ApiException("Shift not pending approval");
        }
        String reason = request.getReason() == null ? "" : request.getReason().trim();
        if (reason.isEmpty()) {
            throw new ApiException("A reason is required to send a count back");
        }
        User manager = verifyManagerCredentials(request.getManagerEmail(), request.getPassword());
        requireSecondApproverForShift(shift, manager);

        java.util.Map<String, Object> rejectedAttempt = new java.util.LinkedHashMap<>();
        rejectedAttempt.put("shiftId", shift.getId());
        rejectedAttempt.put("closingCash", shift.getClosingCash());
        rejectedAttempt.put("expectedCash", shift.getExpectedCash());
        rejectedAttempt.put("variance", shift.getVariance());
        rejectedAttempt.put("closedBy", shift.getClosedBy() == null ? null : shift.getClosedBy().getFullName());
        rejectedAttempt.put("rejectedBy", manager.getFullName());
        rejectedAttempt.put("reason", reason);
        auditService.log(manager, "SHIFT_CLOSE_REJECTED", "Shift", String.valueOf(shiftId), rejectedAttempt, "REOPENED");

        shift.setStatus("OPEN");
        shift.setClosingCash(null);
        shift.setExpectedCash(null);
        shift.setVariance(null);
        shift.setClosedBy(null);
        shift.setClosedAt(null);
        shift.setApprovedBy(null);
        shift.setApprovedAt(null);
        shift.setApprovalNote("Recount requested by " + manager.getFullName() + ": " + reason);
        shift.setPendingZFigures(null); // the rejected count's frozen figures are discarded; the next close takes new ones
        return toResponse(shiftRepository.save(shift));
    }

    @Transactional(readOnly = true)
    public List<ShiftDtos.ShiftResponse> listPendingApproval(Long storeFilter) {
        StoreScopeGuard.ListScope scope = storeScope.listScope(storeFilter, "shift pending approval");
        return storeScope.filterRows(scope, shiftRepository.findByStatusOrderByClosedAtAscIdAsc("PENDING_APPROVAL"),
                        ShiftService::storeIdOfShift)
                .stream().map(this::toResponse).collect(Collectors.toList());
    }

    /**
     * The shift this device/cashier is working with: the OPEN one, else the register's PENDING_APPROVAL one
     * (so the POS can say "waiting for a manager" instead of offering to open a shift that would be refused).
     * Null when neither exists. Never guesses between several.
     */
    @Transactional(readOnly = true)
    public ShiftDtos.ShiftResponse getActiveShift() {
        Shift active = findActiveShift(userRepository.findByEmail(SecurityUtil.currentUsername()).orElseThrow());
        return active == null ? null : toResponse(active);
    }

    /**
     * The one resolution of "the shift this device/cashier is working with" (OPEN, else the register's single
     * PENDING_APPROVAL one), shared with the X Report so no second register-resolution exists.
     */
    @Transactional(readOnly = true)
    public Shift findActiveShift(User actor) {
        Long expectedStoreId = resolveLookupStoreId();
        Shift open = ShiftResolver.resolveReceivingShift(shiftRepository, actor, expectedStoreId, false);
        if (open != null) {
            return open;
        }
        Long registerId = ShiftResolver.effectiveRegisterId();
        List<Shift> pending = registerId != null
                ? shiftRepository.findByRegisterIdAndStatusIn(registerId, java.util.Set.of("PENDING_APPROVAL"))
                : shiftRepository.findByOpenedByIdAndStatus(actor.getId(), "PENDING_APPROVAL").stream()
                        .filter(s -> expectedStoreId == null || expectedStoreId.equals(storeIdOfShift(s)))
                        .toList();
        return pending.size() == 1 ? pending.get(0) : null;
    }

    /** Optional store disambiguation (`?storeId=`) for unbound multi-store devices when no register is bound. */
    private Long resolveLookupStoreId() {
        Long deviceStoreId = ShiftResolver.assignedDeviceStoreId();
        if (deviceStoreId != null) {
            return deviceStoreId;
        }
        var attrs = org.springframework.web.context.request.RequestContextHolder.getRequestAttributes();
        if (!(attrs instanceof org.springframework.web.context.request.ServletRequestAttributes sra)) {
            return null;
        }
        String raw = sra.getRequest().getParameter("storeId");
        if (raw == null || raw.isBlank()) {
            return null;
        }
        try {
            long requested = Long.parseLong(raw.trim());
            if (storeAccess != null && !storeAccess.canUseStore(requested)) {
                throw new AccessDeniedException("Not authorized for this store");
            }
            return requested;
        } catch (NumberFormatException ignored) {
            return null;
        }
    }

    private ShiftDtos.ShiftResponse toResponse(Shift shift) {
        ShiftDtos.ShiftResponse resp = new ShiftDtos.ShiftResponse();
        resp.setId(shift.getId());
        resp.setStatus(shift.getStatus());
        resp.setOpenedAt(shift.getOpenedAt());
        resp.setClosedAt(shift.getClosedAt());
        resp.setOpeningCash(shift.getOpeningCash());
        resp.setClosingCash(shift.getClosingCash());
        resp.setExpectedCash(shift.getExpectedCash());
        resp.setVariance(shift.getVariance());
        resp.setOpenedBy(shift.getOpenedBy() != null ? shift.getOpenedBy().getId() : null);
        resp.setClosedBy(shift.getClosedBy() != null ? shift.getClosedBy().getId() : null);
        resp.setApprovedBy(shift.getApprovedBy() != null ? shift.getApprovedBy().getId() : null);
        resp.setApprovedAt(shift.getApprovedAt());
        resp.setOpenedByName(shift.getOpenedBy() != null ? shift.getOpenedBy().getFullName() : null);
        resp.setClosedByName(shift.getClosedBy() != null ? shift.getClosedBy().getFullName() : null);
        resp.setApprovedByName(shift.getApprovedBy() != null ? shift.getApprovedBy().getFullName() : null);
        resp.setApprovalNote(shift.getApprovalNote());
        resp.setStoreId(shift.getStore() != null ? shift.getStore().getId() : null);
        resp.setStoreName(shift.getStore() != null ? shift.getStore().getName() : null);
        if (shift.getRegister() != null) {
            resp.setRegisterId(shift.getRegister().getId());
            resp.setRegisterCode(shift.getRegister().getCode());
            resp.setRegisterName(shift.getRegister().getName());
        }
        ShiftCashService.Breakdown cash = shiftCashService.breakdown(shift);
        // Blind Cash Count (C-05):
        // - OPEN shifts: hide expectedCash and cash breakdown for ALL users until submitted for close.
        // - PENDING_APPROVAL shifts: restrict expectedCash/variance visibility strictly to SHIFTS_VARIANCE_APPROVE / OWNER.
        // - CLOSED shifts: full reconciled figures are visible.
        String status = shift.getStatus();
        boolean canSeePendingExpected = com.kaknnea.pos.util.RoleUtil.hasRole("OWNER")
                || ShiftPermissions.callerHoldsAny(ShiftPermissions.VARIANCE_APPROVE);
        if ("OPEN".equals(status)) {
            resp.setExpectedCash(null);
            resp.setVariance(null);
            resp.setCashSales(null);
            resp.setCashRepayments(null);
            resp.setCashRefunds(null);
            resp.setManualCashEvents(null);
        } else if ("PENDING_APPROVAL".equals(status) && !canSeePendingExpected) {
            resp.setExpectedCash(null);
            resp.setVariance(null);
            resp.setCashSales(null);
            resp.setCashRepayments(null);
            resp.setCashRefunds(null);
            resp.setManualCashEvents(null);
        } else {
            resp.setCashSales(cash.cashSales());
            resp.setCashRepayments(cash.cashRepayments());
            resp.setCashRefunds(cash.cashRefunds());
            resp.setManualCashEvents(cash.manualCashEvents());
        }
        if (shift.getId() != null) {
            var view = saleRepository.salesByShift(shift.getId());
            if (view != null) {
                resp.setSalesTotal(view.getTotal());
                resp.setSalesCount(view.getCount());
            }
        }
        return resp;
    }

    private void requireShiftStoreAccess(Shift shift) {
        Long storeId = storeIdOfShift(shift);
        if (storeAccess != null && storeId != null) {
            storeAccess.requireStoreAccess(storeId);
        }
    }

    private void requireSecondApproverForShift(Shift shift, User manager) {
        boolean isOwner = manager.getRoles().stream().anyMatch(r -> "OWNER".equals(r.getName()) || "SUPER_ADMIN".equals(r.getName()));
        if (isOwner) {
            return;
        }
        boolean sameAsOpener = shift.getOpenedBy() != null && shift.getOpenedBy().getId().equals(manager.getId());
        boolean sameAsCloser = shift.getClosedBy() != null && shift.getClosedBy().getId().equals(manager.getId());
        if (sameAsOpener || sameAsCloser) {
            throw new AccessDeniedException("Separation of duties: a second manager or owner must approve or reject this shift variance");
        }
    }

    private User verifyManagerCredentials(String managerEmail, String managerPassword) {
        if (managerEmail == null || managerEmail.isBlank() || managerPassword == null || managerPassword.isBlank()) {
            throw new ApiException("Manager email and password are required");
        }
        User manager = userRepository.findByEmail(managerEmail.trim())
                .orElseThrow(() -> new ApiException("Manager not found"));
        requireActiveAndUnlocked(manager);
        // the permission decides, not the role's name: SHIFTS_VARIANCE_APPROVE (the OWNER holds everything)
        requireHolds(manager, ShiftPermissions.VARIANCE_APPROVE);
        if (!passwordEncoder.matches(managerPassword, manager.getPasswordHash())) {
            recordApproverFailure(manager);
            throw new ApiException("Invalid credentials");
        }
        return manager;
    }

    /** The user whose credentials are presented must hold one of [required] (a permission, never a role name). */
    private void requireHolds(User user, java.util.List<String> required) {
        if (!ShiftPermissions.holdsAny(authorityService.snapshot(user.getEmail()).permissions(), required)) {
            throw new ApiException("User does not have manager privileges");
        }
    }

    private User verifyManagerOverrideCredentials(String managerEmail, String managerPassword) {
        if (managerEmail == null || managerEmail.isBlank()) {
            throw new ApiException("Manager email is required for force close");
        }
        if (managerPassword == null || managerPassword.isBlank()) {
            throw new ApiException("Manager password is required for force close");
        }
        User manager = userRepository.findByEmail(managerEmail.trim())
                .orElseThrow(() -> new ApiException("Manager not found"));
        requireActiveAndUnlocked(manager);
        // the permission decides, not the role's name: SHIFTS_CURRENT_FORCE_CLOSE (the OWNER holds everything)
        requireHolds(manager, ShiftPermissions.FORCE_CLOSE);
        if (!passwordEncoder.matches(managerPassword, manager.getPasswordHash())) {
            recordApproverFailure(manager);
            throw new ApiException("Invalid manager credentials");
        }
        return manager;
    }

    private void requireActiveAndUnlocked(User manager) {
        if (!manager.isActive()) {
            throw new ApiException("Approver account is inactive");
        }
        if (manager.getLockoutUntil() != null && manager.getLockoutUntil().isAfter(Instant.now())) {
            throw new ApiException("Approver account is locked. Try again later.");
        }
    }

    private void recordApproverFailure(User manager) {
        if (transactionManager != null && manager.getId() != null) {
            var tx = new org.springframework.transaction.support.TransactionTemplate(transactionManager);
            tx.setPropagationBehavior(org.springframework.transaction.TransactionDefinition.PROPAGATION_REQUIRES_NEW);
            tx.executeWithoutResult(status -> {
                User fresh = userRepository.findById(manager.getId()).orElse(manager);
                fresh.setFailedLoginAttempts(fresh.getFailedLoginAttempts() + 1);
                if (fresh.getFailedLoginAttempts() >= 5) {
                    fresh.setLockoutUntil(Instant.now().plusSeconds(15 * 60));
                    fresh.setFailedLoginAttempts(0);
                }
                userRepository.saveAndFlush(fresh);
            });
            return;
        }
        manager.setFailedLoginAttempts(manager.getFailedLoginAttempts() + 1);
        if (manager.getFailedLoginAttempts() >= 5) {
            manager.setLockoutUntil(Instant.now().plusSeconds(15 * 60));
            manager.setFailedLoginAttempts(0);
        }
        userRepository.save(manager);
    }

    /**
     * The store a shift is opened in.
     * <ul>
     *   <li>Bound POS device: unchanged - the register is the bound one and names the store.</li>
     *   <li>Unbound caller naming a register: the register's store is resolved server-side and the caller must be
     *       authorized for it ({@link StoreAccessService}: active membership). An unknown register and a register in a
     *       store the caller may not use are indistinguishable (both 403).</li>
     *   <li>Unbound caller naming a store: the caller must be authorized for it.</li>
     *   <li>Neither named: legacy single-store compatibility only - if exactly ONE store exists it is used; with
     *       several stores this is a 400, never "the first store". This fallback is for opening a shift only and is
     *       not an authorization for any inventory request.</li>
     * </ul>
     */
    private Store resolveStore(ShiftDtos.OpenShiftRequest request, User actor) {
        Long storeId = request.getStoreId();
        if (ShiftResolver.boundRegisterId() != null) {
            if (storeId == null && request.getRegisterId() != null) {
                // A register belongs to exactly one store, so naming the register names the store.
                storeId = registerService.storeIdOf(request.getRegisterId());
            }
            if (storeId != null) {
                return storeRepository.findById(storeId).orElseThrow(() -> new ApiException("Store not found"));
            }
        } else if (request.getRegisterId() != null) {
            Long registerStoreId = registerService.storeIdOrNull(request.getRegisterId());
            if (registerStoreId == null) {
                throw new AccessDeniedException("Not authorized for this store");
            }
            Store store = storeAccess.requireStoreAccess(registerStoreId);
            if (storeId != null && !storeId.equals(registerStoreId)) {
                throw new ApiException("This register belongs to a different store");
            }
            return store;
        } else if (storeId != null) {
            return storeAccess.requireStoreAccess(storeId);
        }
        Long deviceStoreId = ShiftResolver.assignedDeviceStoreId();
        if (deviceStoreId != null) {
            return storeAccess.requireStoreAccess(deviceStoreId);
        }
        if (userStoreRepository != null && actor != null && actor.getId() != null) {
            List<Long> assigned = userStoreRepository.findActiveStoreIdsByUserId(actor.getId());
            if (assigned.size() == 1) {
                return storeAccess.requireStoreAccess(assigned.get(0));
            }
        }
        List<Store> stores = storeRepository.findAll();
        if (stores.isEmpty()) {
            throw new ApiException("No store configured");
        }
        if (stores.size() > 1) {
            throw new ApiException("Store is required");
        }
        return stores.get(0);
    }

    private BigDecimal zeroIfNull(BigDecimal value) {
        return value == null ? BigDecimal.ZERO : value;
    }
}
