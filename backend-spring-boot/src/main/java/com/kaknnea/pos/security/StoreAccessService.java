package com.kaknnea.pos.security;

import com.kaknnea.pos.domain.Register;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.repository.RegisterRepository;
import com.kaknnea.pos.repository.StoreRepository;
import com.kaknnea.pos.repository.UserRepository;
import com.kaknnea.pos.repository.UserStoreRepository;
import com.kaknnea.pos.service.PolicyGate;
import com.kaknnea.pos.service.ShiftResolver;
import com.kaknnea.pos.util.RoleUtil;
import com.kaknnea.pos.util.SecurityUtil;
import java.util.HashSet;
import java.util.List;
import java.util.Set;
import org.springframework.security.access.AccessDeniedException;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

/**
 * The authorization boundary for store-scoped inventory: a {@code storeId} sent by a client is a REQUEST, never
 * proof that the caller may use that store.
 *
 * <p>The caller's trusted store is the store of the register its device is bound to
 * (device -> register -> store; the device comes from the terminal id signed into the login token, see
 * {@link DeviceContextFilter}). A request is allowed only when it names exactly that store. Everything else is
 * refused with 403 and nothing is read or written:
 * <ul>
 *   <li>a caller without a bound, active device - there is no user-to-store membership yet, so nothing proves which
 *       store such a caller may use (an {@code X-Register-Id} header is not proof either);</li>
 *   <li>a bound device naming another store.</li>
 * </ul>
 * There is no "store 1" and no "first store" fallback anywhere in here. A missing store id is a 400, except where a caller
 * explicitly goes through {@link #resolveStoreId}: that accepts a missing id only when the caller has exactly ONE permitted
 * store (older clients that never sent a store id), and never picks one of several.
 */
@Service
public class StoreAccessService {

    private final StoreRepository storeRepository;
    private final RegisterRepository registerRepository;
    private final UserRepository userRepository;
    private final UserStoreRepository userStoreRepository;
    private final PolicyGate policyGate;

    public StoreAccessService(StoreRepository storeRepository, RegisterRepository registerRepository,
                              UserRepository userRepository, UserStoreRepository userStoreRepository,
                              @org.springframework.context.annotation.Lazy PolicyGate policyGate) {
        this.storeRepository = storeRepository;
        this.registerRepository = registerRepository;
        this.userRepository = userRepository;
        this.userStoreRepository = userStoreRepository;
        this.policyGate = policyGate;
    }

    /**
     * Checks that the current caller may operate on {@code storeId} and returns that store.
     *
     * <p>Authorization is decided before existence, so a caller cannot use the difference between "unknown store" and
     * "not yours" to probe which store ids exist.
     */
    @Transactional(readOnly = true)
    public Store requireStoreAccess(Long storeId) {
        if (storeId == null) {
            throw new ApiException("Store is required");
        }
        if (hasTrustedDevice()) {
            // A device that fixes the store (bound to a register, or a phone / screen assigned a store): only that store,
            // intersected with the caller's active store memberships (unless Top Management / SYSTEM_GLOBAL_ACCESS).
            Long trusted = trustedStoreId();
            if (trusted == null || !trusted.equals(storeId) || !deviceStorePermittedForCaller(trusted)) {
                throw new AccessDeniedException("Not authorized for this store");
            }
        } else if (!hasSystemGlobalAccess() && !hasActiveMembership(storeId)) {
            // Top Management (SYSTEM_GLOBAL_ACCESS) on a device that fixes no store - the web panel - reads AND writes every store without a
            // membership, exactly as canUseStore answers; a device that fixes a store still pins even them to it (the branch above)
            throw new AccessDeniedException("Not authorized for this store");
        }
        return storeRepository.findById(storeId).orElseThrow(() -> new ApiException("Store not found"));
    }

    /**
     * The store a store-scoped READ is for (stock levels, counts, valuation, movements): a caller with {@link #hasAllStoresAccess()
     * all-stores access} may read ANY store they name - no membership, no device store needed (it must exist, else 400 "Store not found"),
     * the same rule as {@link #resolveReadScope}. Everyone else, and every request that names no store, goes through
     * {@link #requireStoreAccessOrDefault}. Writes never come here: they stay with {@link #requireStoreAccess}.
     */
    @Transactional(readOnly = true)
    public Store requireReadableStore(Long requestedStoreId) {
        if (requestedStoreId != null && hasAllStoresAccess()) {
            return storeRepository.findById(requestedStoreId).orElseThrow(() -> new ApiException("Store not found"));
        }
        return requireStoreAccessOrDefault(requestedStoreId);
    }

    /**
     * {@link #requireStoreAccess} as a plain answer (plus the only-store fallback, which {@code requireStoreAccess} does not
     * have): true when the caller may use {@code storeId}. It never
     * throws, so a caller that wants to log or allow a refusal (AUDIT mode) can do so without the exception marking the
     * surrounding transaction rollback-only.
     */
    @Transactional(readOnly = true)
    public boolean canUseStore(Long storeId) {
        if (storeId == null) {
            return false;
        }
        if (hasTrustedDevice()) {
            Long trusted = trustedStoreId();
            if (trusted != null) {
                return trusted.equals(storeId) && deviceStorePermittedForCaller(trusted);
            }
        } else if (hasSystemGlobalAccess() || hasActiveMembership(storeId)) {
            // a SYSTEM_GLOBAL_ACCESS holder on a device that fixes no store may use any store; a device with a store is fixed to it
            return true;
        }
        // no device store and no membership: a one-store database still lets its only store be used (see resolve())
        return permittedStoreIds().isEmpty() && storeId.equals(onlyStoreId());
    }

    /** The outcome of {@link #resolve}: the store, and whether it is only "the only store in the database". */
    public record Resolution(Long storeId, boolean onlyStoreFallback) {}

    /**
     * THE store-resolution order, shared by every path that needs a store (stops at the first that applies):
     * <ol>
     *   <li>the store the client SENT (the caller still has to be allowed to use it);</li>
     *   <li>the bound device's store (device -> register -> store) and</li>
     *   <li>the caller's single permitted store (both are {@link #permittedStoreIds()} with one element);</li>
     *   <li>the ONLY store in the database - for a shop whose users have no membership yet; logged as
     *       {@code STORE_FALLBACK_ONLY_STORE}; never used when two or more stores exist;</li>
     *   <li>otherwise a 400 "choose a store". Never store 1, never "the first store".</li>
     * </ol>
     */
    @Transactional(readOnly = true)
    public Resolution resolve(Long requestedStoreId) {
        Resolution r = tryResolve(requestedStoreId);
        if (r != null) {
            return r;
        }
        if (permittedStoreIds().size() > 1) {
            throw new ApiException("Store is required: this user has several stores, choose a store (send storeId)");
        }
        throw new ApiException("Store is required: choose a store (send storeId; this user has no assigned store)");
    }

    /**
     * {@link #resolve} that answers {@code null} instead of a 400 when no store can be resolved (several permitted stores, or none
     * in a database with several). For callers that must carry on without a store - a held ticket is held even when nobody can say
     * which store it belongs to. It throws nothing, so it cannot mark a surrounding transaction rollback-only.
     */
    @Transactional(readOnly = true)
    public Resolution tryResolve(Long requestedStoreId) {
        if (requestedStoreId != null) {
            return new Resolution(requestedStoreId, false);
        }
        Set<Long> permitted = permittedStoreIds();
        if (permitted.size() == 1) {
            return new Resolution(permitted.iterator().next(), false);
        }
        if (permitted.size() > 1) {
            return null;
        }
        Long only = onlyStoreId();
        if (only != null) {
            policyGate.logNoticeDurably(PolicyGate.Rule.STORE_FALLBACK_ONLY_STORE, only,
                    "no store sent, no device store, no membership: the only store was used");
            return new Resolution(only, true);
        }
        return null;
    }

    /** The id of the only store, or null when there are none or several. (The table has no "active" flag: every row counts.) */
    @Transactional(readOnly = true)
    public Long onlyStoreId() {
        List<Store> stores = storeRepository.findAll();
        return stores.size() == 1 ? stores.get(0).getId() : null;
    }

    /**
     * The store id to use for a request (see {@link #resolve}). The result still has to be authorized, except when it is the
     * only-store fallback, which needs no membership.
     */
    @Transactional(readOnly = true)
    public Long resolveStoreId(Long requestedStoreId) {
        return resolve(requestedStoreId).storeId();
    }

    /**
     * The one entry point for a request that names a store but may leave it out: resolves it with {@link #resolve} and then
     * authorizes it with {@link #requireStoreAccess} (the only-store fallback needs no membership).
     */
    @Transactional(readOnly = true)
    public Store requireStoreAccessOrDefault(Long requestedStoreId) {
        Resolution r = resolve(requestedStoreId);
        if (r.onlyStoreFallback()) {
            return storeRepository.findById(r.storeId()).orElseThrow(() -> new ApiException("Store not found"));
        }
        return requireStoreAccess(r.storeId());
    }

    /**
     * The stores a caller may READ or choose among: {@link #permittedStoreIds()}, or - for a caller with none, in a database with
     * exactly one store - that store (the same fallback as {@link #resolve}, so a one-store shop behaves as before memberships).
     */
    @Transactional(readOnly = true)
    public Set<Long> usableStoreIds() {
        Set<Long> permitted = permittedStoreIds();
        if (!permitted.isEmpty()) {
            return permitted;
        }
        Long only = onlyStoreId();
        return only == null ? Set.of() : Set.of(only);
    }

    /** What a read-only, report-style endpoint may show: every store, or exactly these stores (possibly none). */
    public record ReadScope(boolean allStores, Set<Long> storeIds) {}

    /** True when the caller holds the SYSTEM_GLOBAL_ACCESS permission (V199: the OWNER and SYSTEM_ADMIN roles hold it). A permission, never a role name. */
    public boolean hasSystemGlobalAccess() {
        return RoleUtil.hasAuthority(AuthConstants.PERM_SYSTEM_GLOBAL_ACCESS);
    }

    /**
     * True when the caller may see every store at once: they hold SYSTEM_GLOBAL_ACCESS, or their permitted stores include every store
     * that exists (the {@code stores} table has no "active" flag, so every row counts). No role name grants anything. This is the scope half of
     * "Top Management": a guard asks for its endpoint permission AND this.
     */
    @Transactional(readOnly = true)
    public boolean hasAllStoresAccess() {
        if (hasSystemGlobalAccess()) {
            return true;
        }
        Set<Long> usable = usableStoreIds();
        if (usable.isEmpty()) {
            return false;
        }
        return usable.containsAll(storeRepository.findAll().stream().map(Store::getId).toList());
    }

    /**
     * The scope of a READ that has an optional store filter (reports). Never returns more than the caller may see:
     * <ul>
     *   <li>a store id that is sent: allowed for a caller with {@link #hasAllStoresAccess() all-stores access} (it must exist, else
     *       400 "Store not found") or for a permitted store ({@link #requireStoreAccess}); anything else is 403;</li>
     *   <li>no store id: every store for an all-stores caller, otherwise exactly the caller's permitted stores (an empty set when they
     *       have none - the result is then empty, not "everything").</li>
     * </ul>
     */
    @Transactional(readOnly = true)
    public ReadScope resolveReadScope(Long requestedStoreId) {
        boolean all = hasAllStoresAccess();
        if (requestedStoreId != null) {
            if (all) {
                storeRepository.findById(requestedStoreId).orElseThrow(() -> new ApiException("Store not found"));
            } else {
                requireStoreAccess(requestedStoreId);
            }
            return new ReadScope(false, Set.of(requestedStoreId));
        }
        return all ? new ReadScope(true, Set.of()) : new ReadScope(false, permittedStoreIds());
    }

    /**
     * Every store this caller may use right now - the set {@link #requireStoreAccess} would accept - for scoping list
     * results: a bound device gets exactly its active register's store (a phone / screen with an assigned store, that store), anyone else gets their ACTIVE memberships. It
     * is empty (never "everything") when the caller has no trusted store, so an empty set means an empty list.
     */
    @Transactional(readOnly = true)
    public Set<Long> permittedStoreIds() {
        if (hasTrustedDevice()) {
            Long trusted = trustedStoreId();
            return (trusted == null || !deviceStorePermittedForCaller(trusted)) ? Set.of() : Set.of(trusted);
        }
        User user = currentActiveUser();
        return user == null ? Set.of() : new HashSet<>(userStoreRepository.findActiveStoreIdsByUserId(user.getId()));
    }

    /** True when the caller is allowed to operate on {@code deviceStoreId}: global access, no explicit memberships, or active membership in that store. */
    private boolean deviceStorePermittedForCaller(Long deviceStoreId) {
        if (hasSystemGlobalAccess()) {
            return true;
        }
        User user = currentActiveUser();
        if (user == null) {
            return true;
        }
        var memberships = userStoreRepository.findActiveStoreIdsByUserId(user.getId());
        return memberships.isEmpty() || memberships.contains(deviceStoreId);
    }

    /**
     * True when the calling device fixes the caller to one store: it is bound to a register, or - a waiter phone, a kitchen screen - top
     * management assigned it a store. Membership is then not consulted: the device decides.
     */
    public boolean hasTrustedDevice() {
        return ShiftResolver.boundRegisterId() != null || ShiftResolver.assignedDeviceStoreId() != null;
    }

    /**
     * The store of the calling device - its register's, else the store assigned to it - or null when the caller has no trusted store
     * context.
     */
    @Transactional(readOnly = true)
    public Long trustedStoreId() {
        Long registerId = ShiftResolver.boundRegisterId();
        if (registerId == null) {
            return ShiftResolver.assignedDeviceStoreId();
        }
        Register register = registerRepository.findById(registerId).orElse(null);
        if (register == null || !register.isActive() || register.getStore() == null) {
            return null;
        }
        return register.getStore().getId();
    }

    /**
     * The calling user as resolved from the verified authentication context (never from the request), or null when
     * there is none, the user no longer exists, or the user is deactivated.
     */
    @Transactional(readOnly = true)
    public User currentActiveUser() {
        String username = SecurityUtil.currentUsername();
        if (username == null || username.isBlank()) {
            return null;
        }
        return userRepository.findByEmail(username).filter(User::isActive).orElse(null);
    }

    private boolean hasActiveMembership(Long storeId) {
        User user = currentActiveUser();
        return user != null && userStoreRepository.existsByUserIdAndStoreIdAndActiveTrue(user.getId(), storeId);
    }
}
