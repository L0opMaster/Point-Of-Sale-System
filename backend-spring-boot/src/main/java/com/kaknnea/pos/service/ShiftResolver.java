package com.kaknnea.pos.service;

import com.kaknnea.pos.domain.Shift;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.ShiftRepository;
import com.kaknnea.pos.util.RoleUtil;
import org.springframework.web.context.request.RequestContextHolder;
import org.springframework.web.context.request.ServletRequestAttributes;

import java.util.List;
import java.util.Set;

/**
 * Finds the shift that RECEIVES money for the transaction being processed.
 *
 * <p>The receiving shift belongs to the cashier / register taking the payment - never to whoever created the
 * ticket (Sale.shift_id keeps that original meaning and is not consulted for drawer ownership).
 *
 * <p>Register context: the client names the register it is operating with the {@value #REGISTER_HEADER} request
 * header. Without it, the cashier's own OPEN shift is used when it is unambiguous. The header is validated, not
 * trusted: the register's active shift must be OPEN and belong to the caller (managers may take payments on a
 * cashier's drawer). A shift of another store is never selected when the transaction's store is known.
 * It is a plain utility (no bean) so services built by hand in unit tests keep their constructors.
 */
public final class ShiftResolver {

    public static final String REGISTER_HEADER = "X-Register-Id";
    /** A register is "taken" while its shift is in one of these states. */
    public static final Set<String> ACTIVE_STATUSES = Set.of("OPEN", "PENDING_APPROVAL");

    private ShiftResolver() {}

    /** The register id sent by the current HTTP request, or null (also null outside a request). */
    public static Long requestedRegisterId() {
        if (!(RequestContextHolder.getRequestAttributes() instanceof ServletRequestAttributes attrs)) {
            return null;
        }
        String value = attrs.getRequest().getHeader(REGISTER_HEADER);
        if (value == null || value.isBlank()) {
            return null;
        }
        try {
            return Long.parseLong(value.trim());
        } catch (NumberFormatException e) {
            throw new ApiException("Invalid " + REGISTER_HEADER + " header");
        }
    }

    /** The register the calling device is bound to (set by DeviceContextFilter), or null for an unbound/unknown device. */
    public static Long boundRegisterId() {
        if (!(RequestContextHolder.getRequestAttributes() instanceof ServletRequestAttributes attrs)) {
            return null;
        }
        Object value = attrs.getRequest().getAttribute(com.kaknnea.pos.security.DeviceContextFilter.BOUND_REGISTER_ATTRIBUTE);
        return value instanceof Long id ? id : null;
    }

    /**
     * The store assigned to the calling device when it holds no register (set by DeviceContextFilter), or null. A waiter phone or a
     * kitchen screen is never bound to a register; this is what ties it to a branch.
     */
    public static Long assignedDeviceStoreId() {
        if (!(RequestContextHolder.getRequestAttributes() instanceof ServletRequestAttributes attrs)) {
            return null;
        }
        Object value = attrs.getRequest().getAttribute(com.kaknnea.pos.security.DeviceContextFilter.DEVICE_STORE_ATTRIBUTE);
        return value instanceof Long id ? id : null;
    }

    /**
     * Which register this request operates, in priority order:
     * <ol>
     *   <li>the register the calling device is bound to;</li>
     *   <li>{@value #REGISTER_HEADER} - only for an unbound (legacy) device;</li>
     *   <li>none: the caller's single open shift is used as the legacy fallback.</li>
     * </ol>
     * A bound device that sends a header for a different register is refused outright - the header never
     * overrides a binding. (An authorized register switch is a rebind of the device, not a header.)
     */
    public static Long effectiveRegisterId() {
        Long bound = boundRegisterId();
        Long header = requestedRegisterId();
        if (bound != null) {
            if (header != null && !header.equals(bound)) {
                throw new ApiException("This device is bound to a different register than the one requested ("
                        + REGISTER_HEADER + " conflicts with the device's register)");
            }
            return bound;
        }
        return header;
    }

    /**
     * Holders of SHIFTS_CURRENT_FORCE_CLOSE (the OWNER role holds every permission) may act on any cashier's shift:
     * close it, or work on its tickets. Reading a shift's report is a different, wider right: {@link #mayViewAnyShiftReport()}.
     */
    public static boolean canManageAnyShift() {
        return ShiftPermissions.callerHoldsAny(ShiftPermissions.FORCE_CLOSE);
    }

    /** May the caller read the X / Z report of a shift somebody else opened? SHIFTS_REPORTS_VIEW_ALL. */
    public static boolean mayViewAnyShiftReport() {
        return ShiftPermissions.callerHoldsAny(ShiftPermissions.REPORTS_VIEW_ALL);
    }

    /**
     * Pins {@code shift} as the receiving shift of the money about to be written, for the rest of the calling
     * transaction: resolve -> LOCK -> revalidate. Takes the shift row's lock (the same one a close, an approval
     * and a cash event take) and re-reads its status under it. A close that already won is seen here as CLOSED
     * and the payment is refused; a payment that wins the lock makes the close wait and then count it. Either
     * way a payment can never be attributed to a shift that was finalized without it.
     *
     * <p>Used for EVERY payment-like write (cash and non-cash alike: sale payments, refunds, credit repayments,
     * collections). Must run inside the writing transaction - the lock is held until it commits.
     *
     * @return {@code shift}, or null when there is no shift (shifts not required)
     */
    public static Shift lockForReceiving(ShiftRepository shifts, Shift shift) {
        if (shift == null || shift.getId() == null) {
            return shift;
        }
        String status = shifts.lockStatusById(shift.getId());
        if (!"OPEN".equals(status)) {
            throw new ApiException("Shift #" + shift.getId() + " is " + status
                    + " and can no longer take payments - the register's current shift must receive them");
        }
        return shift;
    }

    /**
     * @param expectedStoreId the store the transaction belongs to when known (else null)
     * @param strict          true for money movements: a locked register or an ambiguous choice is an error;
     *                        false for lookups (current shift, ticket creation): those simply yield null
     * @return the OPEN shift that should own the transaction, or null when there is none
     */
    public static Shift resolveReceivingShift(ShiftRepository shifts, User actor, Long expectedStoreId, boolean strict) {
        if (actor == null) {
            return null;
        }
        Long registerId = effectiveRegisterId();
        Shift shift;
        if (registerId != null) {
            List<Shift> active = shifts.findByRegisterIdAndStatusIn(registerId, ACTIVE_STATUSES);
            if (active.isEmpty()) {
                return null;
            }
            shift = active.get(0);
            if (!"OPEN".equals(shift.getStatus())) {
                if (strict) {
                    throw new ApiException("This register is locked: its shift is waiting for manager approval");
                }
                return null;
            }
            boolean owner = shift.getOpenedBy() != null && shift.getOpenedBy().getId().equals(actor.getId());
            if (!owner && !canManageAnyShift()) {
                if (strict) {
                    throw new ApiException("This register's shift belongs to another cashier");
                }
                return null;
            }
        } else {
            List<Shift> open = shifts.findByOpenedByIdAndStatus(actor.getId(), "OPEN");
            if (expectedStoreId != null) {
                open = open.stream()
                        .filter(s -> s.getStore() != null && expectedStoreId.equals(s.getStore().getId()))
                        .toList();
            }
            if (open.isEmpty()) {
                if (strict && shifts.findByOpenedByIdAndStatus(actor.getId(), "PENDING_APPROVAL").stream()
                        .anyMatch(s -> expectedStoreId == null || expectedStoreId.equals(storeIdOfShift(s)))) {
                    throw new ApiException("Your register is locked: its shift is waiting for manager approval");
                }
                return null;
            }
            if (open.size() > 1) {
                if (strict) {
                    throw new ApiException("More than one of your shifts is open - send the register in the "
                            + REGISTER_HEADER + " header");
                }
                return null;
            }
            shift = open.get(0);
        }
        if (expectedStoreId != null && shift.getStore() != null && !expectedStoreId.equals(shift.getStore().getId())) {
            if (strict) {
                throw new ApiException("This shift belongs to a different store than the transaction");
            }
            return null;
        }
        return shift;
    }

    private static Long storeIdOfShift(Shift shift) {
        if (shift.getStore() != null) {
            return shift.getStore().getId();
        }
        return shift.getRegister() != null && shift.getRegister().getStore() != null
                ? shift.getRegister().getStore().getId()
                : null;
    }
}
