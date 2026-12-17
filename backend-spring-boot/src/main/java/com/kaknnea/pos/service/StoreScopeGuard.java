package com.kaknnea.pos.service;

import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.StoreRepository;
import com.kaknnea.pos.security.StoreAccessService;
import java.math.BigDecimal;
import java.util.List;
import java.util.Set;
import java.util.function.Function;
import org.springframework.security.access.AccessDeniedException;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

/**
 * Store-scope rules for the places that used to default to "store 1" or never checked the store at all (purchasing, returns,
 * a new product's opening stock), applying the AUDIT / ENFORCE setting of {@link PolicyGate}:
 * <ul>
 *   <li>the store to WRITE to is the one the client sent, else the caller's own store (device -> register -> store, else their
 *       single permitted store), else 400 - never "store 1" and never "the first store" ({@link #resolveForWrite});</li>
 *   <li>a store the caller may not use is logged as {@code STORE_SCOPE_VIOLATION} and allowed in AUDIT mode, logged and
 *       refused with 403 in ENFORCE mode ({@link #authorize});</li>
 *   <li>a LIST is narrowed to the caller's stores in ENFORCE mode; in AUDIT mode it is returned whole and the rows of other
 *       stores are counted in the log ({@link #listScope}, {@link #filterRows}). A caller who may see every store (OWNER, or a
 *       member of every store) sees everything and may pick one store with a filter.</li>
 * </ul>
 */
@Service
public class StoreScopeGuard {

    private final StoreAccessService storeAccess;
    private final PolicyGate policyGate;
    private final StoreRepository storeRepository;

    public StoreScopeGuard(StoreAccessService storeAccess, PolicyGate policyGate, StoreRepository storeRepository) {
        this.storeAccess = storeAccess;
        this.policyGate = policyGate;
        this.storeRepository = storeRepository;
    }

    /**
     * The store a write goes to: {@code requestedStoreId} when sent, else the caller's single store (400 when they have none
     * or several), then {@link #authorize}.
     */
    @Transactional
    public Store resolveForWrite(Long requestedStoreId, String what) {
        StoreAccessService.Resolution r = storeAccess.resolve(requestedStoreId);
        if (r.onlyStoreFallback()) {
            return storeRepository.findById(r.storeId()).orElseThrow(() -> new ApiException("Store not found"));
        }
        return authorize(r.storeId(), what);
    }

    /** Checks the caller may use {@code storeId}: AUDIT logs and allows, ENFORCE logs (durably) and throws 403. A one-store database lets its only store be used by anyone. */
    @Transactional
    public Store authorize(Long storeId, String what) {
        if (storeId == null) {
            throw new ApiException("Store is required");
        }
        if (storeAccess.canUseStore(storeId)) {
            return storeRepository.findById(storeId).orElseThrow(() -> new ApiException("Store not found"));
        }
        String detail = what + ": the caller may not use store " + storeId;
        if (policyGate.enforces(PolicyGate.Rule.STORE_SCOPE_VIOLATION)) {
            policyGate.logViolationDurably(PolicyGate.Rule.STORE_SCOPE_VIOLATION, storeId, null, null, detail);
            throw new AccessDeniedException("Not authorized for this store");
        }
        // AUDIT: logged in its own transaction, so it works from read-only requests and survives a later failure
        policyGate.logViolationDurably(PolicyGate.Rule.STORE_SCOPE_VIOLATION, storeId, null, null, detail);
        return storeRepository.findById(storeId).orElseThrow(() -> new ApiException("Store not found"));
    }

    /**
     * What a list may show. {@code restrictTo} is the set of store ids to narrow to, or null for no narrowing;
     * {@code explicitFilter} is true when the caller asked for one store (rows with no store are then left out);
     * {@code permitted} is the caller's own stores, or null for an all-stores caller.
     */
    public record ListScope(Set<Long> restrictTo, boolean explicitFilter, Set<Long> permitted, String what) {

        /** True when this row of {@code storeId} is shown. */
        public boolean shows(Long storeId) {
            if (restrictTo == null) {
                return true;
            }
            return storeId == null ? !explicitFilter : restrictTo.contains(storeId);
        }

        /** True when AUDIT mode shows rows the caller may not see (so they are counted in the log). */
        boolean countsExcess() {
            return restrictTo == null && permitted != null;
        }

        /** True when {@code storeId} is a store of another caller (null never is). */
        boolean isOtherStore(Long storeId) {
            return permitted != null && storeId != null && !permitted.contains(storeId);
        }
    }

    /** Authorizes an optional store filter and works out what the caller may list (see {@link ListScope}). */
    @Transactional
    public ListScope listScope(Long storeFilter, String what) {
        if (storeAccess.onlyStoreId() != null) {
            // a one-store database: every row belongs to that store, so nothing is narrowed (rows with no store stay visible, as before)
            if (storeFilter != null) {
                storeRepository.findById(storeFilter).orElseThrow(() -> new ApiException("Store not found"));
            }
            return new ListScope(null, false, null, what);
        }
        boolean all = storeAccess.hasAllStoresAccess();
        if (storeFilter != null) {
            if (all) {
                storeRepository.findById(storeFilter).orElseThrow(() -> new ApiException("Store not found"));
            } else {
                authorize(storeFilter, what + " list");
            }
            return new ListScope(Set.of(storeFilter), true, all ? null : storeAccess.usableStoreIds(), what);
        }
        if (all) {
            return new ListScope(null, false, null, what);
        }
        Set<Long> permitted = storeAccess.usableStoreIds();
        return new ListScope(policyGate.enforcing() ? permitted : null, false, permitted, what);
    }

    /**
     * A {@link ListScope} as database-query parameters, so a PAGED list narrows before it pages (page counts and totals are then
     * right). {@code restrict} false = no narrowing by store; {@code storeIds} is never empty (a placeholder id when not restricting);
     * {@code includeUnassigned} says whether rows with no store are shown.
     */
    public record QueryScope(boolean restrict, Set<Long> storeIds, boolean includeUnassigned) {}

    /** The query form of {@code scope}: exactly the rows {@link ListScope#shows} and {@link #hideUnassigned} would keep. */
    @Transactional(readOnly = true)
    public QueryScope queryScope(ListScope scope) {
        boolean restrict = scope.restrictTo() != null;
        boolean includeUnassigned = restrict ? !scope.explicitFilter() : true;
        if (includeUnassigned && policyGate.enforcing() && !mayManageUnassigned()) {
            includeUnassigned = false;
        }
        Set<Long> ids = restrict && !scope.restrictTo().isEmpty() ? scope.restrictTo() : Set.of(-1L);
        return new QueryScope(restrict, ids, includeUnassigned);
    }

    /**
     * The store whose stock a catalog shows: the store sent, else the caller's one store (bound device -> register -> store, else their
     * single membership); {@code null} (every store together, as before) when the caller has several stores or none.
     *
     * <p>A store that is SENT must be one the caller may read, by the same rule as a report's store filter
     * ({@link StoreAccessService#resolveReadScope}): a caller with all-stores access (OWNER / SYSTEM_GLOBAL_ACCESS - the store switcher) may name
     * any existing store; anyone else only their own (bound device's store, or an active membership) and otherwise gets a 403, in every
     * mode - another branch's stock is not theirs to read. Nothing is logged for the fallback and the "only store" fallback is not used
     * (one store: the sum IS that store).
     */
    @Transactional(readOnly = true)
    public Long catalogStore(Long sentStoreId) {
        if (sentStoreId != null) {
            storeAccess.resolveReadScope(sentStoreId);
            return sentStoreId;
        }
        Set<Long> permitted = storeAccess.permittedStoreIds();
        return permitted.size() == 1 ? permitted.iterator().next() : null;
    }

    /**
     * Company-wide data (the company settings) may be changed by a caller who can use EVERY store: an OWNER, or a member of all of them
     * (a one-store shop: anyone). Anyone else is a violation: AUDIT logs and allows, ENFORCE 403.
     */
    @Transactional
    public void requireAllStores(String what) {
        if (storeAccess.onlyStoreId() != null || storeAccess.hasAllStoresAccess()) {
            return;
        }
        policyGate.logViolationDurably(PolicyGate.Rule.STORE_SCOPE_VIOLATION, null, null, null, what + ": the caller cannot use every store");
        if (policyGate.enforcing()) {
            throw new AccessDeniedException("Company settings need access to every store");
        }
    }

    /** Applies {@code scope} to rows already loaded; in AUDIT mode logs how many rows belong to other stores. */
    @Transactional
    public <T> List<T> filterRows(ListScope scope, List<T> rows, Function<T, Long> storeOf) {
        if (scope.countsExcess()) {
            logExcess(scope, rows.stream().filter(r -> scope.isOtherStore(storeOf.apply(r))).count());
        }
        return rows.stream().filter(r -> scope.shows(storeOf.apply(r))).toList();
    }

    /** AUDIT mode: records that {@code excess} rows of other stores were shown (nothing when zero). */
    @Transactional
    public void logExcess(ListScope scope, long excess) {
        if (excess > 0) {
            policyGate.logViolationDurably(PolicyGate.Rule.STORE_SCOPE_VIOLATION, null, null, BigDecimal.valueOf(excess),
                    excess + " " + scope.what() + " row(s) of other stores listed");
        }
    }

    /**
     * The store a store-scoped report is limited to, or null for "all stores":
     * <ul>
     *   <li>a store that is sent: all-stores callers (OWNER, or a member of every store) may use any existing store; anyone else is
     *       authorized for it (AUDIT logs and allows, ENFORCE 403);</li>
     *   <li>none sent: all-stores callers get everything (combined); a caller with exactly one usable store (a bound device's
     *       store, their single membership, or the only store in the database) gets that store; a caller with several stores
     *       (or none) gets everything in AUDIT mode with the case logged, and in ENFORCE mode a 400 "choose a store" (or 403).</li>
     * </ul>
     */
    @Transactional(readOnly = true)
    public Long resolveReportStore(Long sentStoreId, String what) {
        if (storeAccess.onlyStoreId() != null) {
            // a one-store database: reports are never narrowed (a sale made without a shift has no store and must stay in them)
            return null;
        }
        boolean all = storeAccess.hasAllStoresAccess();
        if (sentStoreId != null) {
            if (!all) {
                authorize(sentStoreId, what);
            }
            // (an unknown store is left to the report itself: some answer 404, the rest an empty report)
            return sentStoreId;
        }
        if (all) {
            return null;
        }
        Set<Long> usable = storeAccess.usableStoreIds();
        if (usable.size() == 1) {
            return usable.iterator().next();
        }
        String detail = what + ": no store sent and the caller has " + usable.size() + " usable stores";
        if (policyGate.enforcing()) {
            policyGate.logViolationDurably(PolicyGate.Rule.STORE_SCOPE_VIOLATION, null, null, null, detail);
            if (usable.isEmpty()) {
                throw new AccessDeniedException("Not authorized for any store");
            }
            throw new ApiException("Store is required: choose a store (send storeId)");
        }
        policyGate.logViolationDurably(PolicyGate.Rule.STORE_SCOPE_VIOLATION, null, null, null, detail);
        return null;
    }

    // ── held tickets: a ticket may have no store ────────────────────────

    /**
     * The store a NEW ticket belongs to: the store sent (authorized: AUDIT logs, ENFORCE 403), else the resolution order (bound
     * device, single permitted store, the only store); {@code null} when none can be resolved - the ticket is still held, it just has no
     * store until someone assigns it. Never throws for "no store".
     */
    @Transactional
    public Store storeForNewTicket(Long sentStoreId, String what) {
        if (sentStoreId != null) {
            return authorize(sentStoreId, what);
        }
        StoreAccessService.Resolution r = storeAccess.tryResolve(null);
        return r == null ? null : storeRepository.findById(r.storeId()).orElse(null);
    }

    /** True for the callers who may work on a ticket that has no store: a holder of SYSTEM_GLOBAL_ACCESS, a manager (whoever may assign a store to tickets and tables), or any caller of a one-store shop. */
    @Transactional(readOnly = true)
    public boolean mayManageUnassigned() {
        return storeAccess.onlyStoreId() != null || com.kaknnea.pos.util.RoleUtil.hasAuthority(com.kaknnea.pos.security.AuthConstants.PERM_SYSTEM_GLOBAL_ACCESS) || policyGate.callerAny(DiningPermissions.ASSIGN_STORE);
    }

    /**
     * A ticket of {@code storeId} (null = no store yet): a store the caller may not use is a violation (AUDIT logs, ENFORCE 403); a
     * ticket with no store is for owners and managers - for anyone else the same, in the same two modes.
     */
    @Transactional
    public void authorizeTicket(Long storeId, String what) {
        if (storeId != null) {
            authorize(storeId, what);
            return;
        }
        if (mayManageUnassigned()) {
            return;
        }
        String detail = what + ": the ticket has no store and the caller is not an owner or manager";
        policyGate.logViolationDurably(PolicyGate.Rule.STORE_SCOPE_VIOLATION, null, null, null, detail);
        if (policyGate.enforcing()) {
            throw new AccessDeniedException("This ticket is not assigned to a store yet");
        }
    }

    /** ENFORCE: drops the rows with no store for a caller who may not manage them (AUDIT leaves them, the case being logged elsewhere). */
    @Transactional(readOnly = true)
    public <T> List<T> hideUnassigned(List<T> rows, Function<T, Long> storeOf) {
        if (!policyGate.enforcing() || mayManageUnassigned()) {
            return rows;
        }
        return rows.stream().filter(r -> storeOf.apply(r) != null).toList();
    }

    /**
     * A store that exists, for PLACING something that has none yet (a ticket, table or reservation from the "Needs a store" list): the
     * owner or manager doing it may not be a member of that store, and placing an unassigned item there is the point.
     */
    @Transactional(readOnly = true)
    public Store requireExisting(Long storeId) {
        if (storeId == null) {
            throw new ApiException("Store is required");
        }
        return storeRepository.findById(storeId).orElseThrow(() -> new ApiException("Store not found"));
    }

    /** Every store (id and name are what callers use) - for the manager placing something in one. */
    @Transactional(readOnly = true)
    public List<Store> allStores() {
        return storeRepository.findAll();
    }
}
