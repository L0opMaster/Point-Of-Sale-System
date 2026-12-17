package com.kaknnea.pos.service;

import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.domain.UserStore;
import com.kaknnea.pos.dto.UserStoreDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.StoreRepository;
import com.kaknnea.pos.repository.UserRepository;
import com.kaknnea.pos.repository.UserStoreRepository;
import com.kaknnea.pos.security.StoreAccessService;
import java.util.List;
import org.springframework.security.access.AccessDeniedException;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

/**
 * User-to-store membership: which stores a user may use from an unbound client (see {@link StoreAccessService}).
 * Nothing here grants anything implicitly - a membership exists only because an administrator granted it.
 */
@Service
public class UserStoreService {

    private final UserRepository userRepository;
    private final StoreRepository storeRepository;
    private final UserStoreRepository userStoreRepository;
    private final StoreAccessService storeAccess;

    public UserStoreService(UserRepository userRepository, StoreRepository storeRepository,
                            UserStoreRepository userStoreRepository, StoreAccessService storeAccess) {
        this.userRepository = userRepository;
        this.storeRepository = storeRepository;
        this.userStoreRepository = userStoreRepository;
        this.storeAccess = storeAccess;
    }

    /**
     * The stores the CALLER (resolved from authentication, never from the request) may use:
     * <ul>
     *   <li>a holder of SYSTEM_GLOBAL_ACCESS: every store (so their app can offer a store picker);</li>
     *   <li>anyone else: their active memberships;</li>
     *   <li>a caller with no membership in a database with exactly ONE store: that store (the same only-store fallback as
     *       {@link StoreAccessService#resolve}), so a one-store shop's apps keep working before memberships are backfilled.</li>
     * </ul>
     * May be empty.
     */
    @Transactional(readOnly = true)
    public List<UserStoreDtos.PermittedStoreResponse> listMine() {
        User me = storeAccess.currentActiveUser();
        if (me == null) {
            throw new AccessDeniedException("Not authorized");
        }
        List<Store> mine;
        if (storeAccess.hasSystemGlobalAccess()) {
            mine = storeRepository.findAll();
        } else {
            mine = userStoreRepository.findActiveByUserIdWithStore(me.getId()).stream().map(UserStore::getStore).toList();
            if (mine.isEmpty()) {
                List<Store> all = storeRepository.findAll();
                mine = all.size() == 1 ? all : mine;
            }
        }
        return mine.stream().map(store -> {
            com.kaknnea.pos.domain.StoreType type = store.getStoreType() == null
                    ? com.kaknnea.pos.domain.StoreType.RESTAURANT
                    : store.getStoreType();
            UserStoreDtos.PermittedStoreResponse r = new UserStoreDtos.PermittedStoreResponse();
            r.setId(store.getId());
            r.setName(store.getName());
            r.setAddress(store.getAddress());
            r.setStoreType(type);
            r.setFeatures(StoreFeaturePolicy.forType(type));
            return r;
        }).toList();
    }

    /**
     * Which stores a user belongs to is what keeps a branch manager inside their own store, so only Top Management changes or lists it: a
     * caller who holds the permission (USERS_STORES_MANAGE) AND may use every store
     * ({@link StoreAccessService#hasAllStoresAccess()}). No role name is consulted - as for the company settings. A branch manager manages
     * their staff but must not hand out store access.
     */
    private void requireTopManagement() {
        if (!com.kaknnea.pos.service.ShiftPermissions.callerHoldsAny(HrPermissions.USERS_STORES_MANAGE) || !storeAccess.hasAllStoresAccess()) {
            throw new com.kaknnea.pos.exception.ActionForbiddenException("Only Top Management can manage which stores a user belongs to.");
        }
    }

    private void requireMayManageTarget(User target, boolean mutating) {
        boolean superAdmin = com.kaknnea.pos.util.RoleUtil.hasRole(com.kaknnea.pos.security.RoleConstants.SUPER_ADMIN);
        boolean owner = com.kaknnea.pos.util.RoleUtil.hasRole(com.kaknnea.pos.security.RoleConstants.OWNER);
        boolean targetIsSuperAdmin = target.getRoles().stream()
                .anyMatch(r -> com.kaknnea.pos.security.RoleConstants.SUPER_ADMIN.equals(r.getName()));
        if (targetIsSuperAdmin && !superAdmin) {
            throw new AccessDeniedException("Only a super administrator can access a SUPER_ADMIN account");
        }
        if (mutating) {
            boolean targetIsProtected = target.getRoles().stream()
                    .anyMatch(r -> com.kaknnea.pos.security.RoleConstants.PROTECTED_ROLES.contains(r.getName()));
            if (targetIsProtected && !(superAdmin || owner)) {
                throw new AccessDeniedException("Only an owner or super administrator can modify store access for a protected account");
            }
        }
    }

    /** Administrator view of a user's memberships, revoked ones included. */
    @Transactional(readOnly = true)
    public List<UserStoreDtos.MembershipResponse> listFor(Long userId) {
        requireTopManagement();
        User target = requireUser(userId);
        requireMayManageTarget(target, false);
        return userStoreRepository.findAllByUserIdWithStore(userId).stream().map(this::toResponse).toList();
    }

    /** Grants, or reactivates, the membership. Repeating it changes nothing. */
    @Transactional
    public UserStoreDtos.MembershipResponse grant(Long userId, Long storeId) {
        requireTopManagement();
        User admin = storeAccess.currentActiveUser();
        if (admin == null) {
            throw new AccessDeniedException("Not authorized");
        }
        User target = requireUser(userId);
        requireMayManageTarget(target, true);
        Store store = storeRepository.findById(storeId).orElseThrow(() -> new ApiException("Store not found"));
        UserStore membership = userStoreRepository.findByUserIdAndStoreId(userId, storeId).orElse(null);
        if (membership == null) {
            membership = new UserStore();
            membership.setUser(target);
            membership.setStore(store);
            membership.setActive(true);
            membership.setGrantedBy(admin);
        } else if (!membership.isActive()) {
            membership.setActive(true);
            membership.setGrantedBy(admin);
        }
        return toResponse(userStoreRepository.saveAndFlush(membership));
    }

    /** Revokes the membership. Repeating it, or revoking one that never existed, is a no-op. */
    @Transactional
    public void revoke(Long userId, Long storeId) {
        requireTopManagement();
        User target = requireUser(userId);
        requireMayManageTarget(target, true);
        storeRepository.findById(storeId).orElseThrow(() -> new ApiException("Store not found"));
        userStoreRepository.findByUserIdAndStoreId(userId, storeId).ifPresent(membership -> {
            if (membership.isActive()) {
                membership.setActive(false);
                userStoreRepository.saveAndFlush(membership);
            }
        });
    }

    private User requireUser(Long userId) {
        return userRepository.findById(userId).orElseThrow(() -> new ApiException("User not found"));
    }

    private UserStoreDtos.MembershipResponse toResponse(UserStore us) {
        UserStoreDtos.MembershipResponse r = new UserStoreDtos.MembershipResponse();
        r.setStoreId(us.getStore().getId());
        r.setStoreName(us.getStore().getName());
        r.setAddress(us.getStore().getAddress());
        r.setActive(us.isActive());
        r.setGrantedBy(us.getGrantedBy() == null ? null : us.getGrantedBy().getId());
        r.setUpdatedAt(us.getUpdatedAt());
        return r;
    }
}
