package com.kaknnea.pos.service;

import com.kaknnea.pos.domain.Device;
import com.kaknnea.pos.domain.Register;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.repository.DeviceRepository;
import com.kaknnea.pos.repository.StoreRepository;
import com.kaknnea.pos.repository.UserRepository;
import com.kaknnea.pos.repository.UserStoreRepository;
import com.kaknnea.pos.security.AuthorityService;
import com.kaknnea.pos.security.JwtUtil;
import java.util.HashSet;
import java.util.List;
import java.util.Set;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

/**
 * Which store a live (WebSocket) connection belongs to, worked out once when it connects - a connection has no HTTP request, so
 * {@code StoreAccessService} (which reads the request) cannot be used. Same order as every other path (decision 10):
 * <ol>
 *   <li>the store the client SENT ({@code ?storeId=} on the connection URL) - for an owner or manager who picks the branch to watch; a store
 *       the user may not use is logged and, in ENFORCE mode, refused (the connection then has no store);</li>
 *   <li>the store of the device the token was issued to ({@code tid} claim -> device -> register -> store);</li>
 *   <li>the user's single active store membership;</li>
 *   <li>the only store in the database;</li>
 *   <li>otherwise unknown: AUDIT keeps sending that connection everything, ENFORCE sends it nothing (see {@link QrOrderBroadcastService}).</li>
 * </ol>
 */
@Service
public class RealtimeStoreResolver {

    /**
     * {@code storeId} is null when the connection's store could not be identified; {@code allStores} marks an OWNER's or all-stores user's
     * unbound screen, which watches every store (decision 23).
     */
    public record Connection(Long storeId, String how, boolean allStores) {
        public Connection(Long storeId, String how) {
            this(storeId, how, false);
        }

        public boolean known() {
            return storeId != null || allStores;
        }
    }

    private final UserRepository userRepository;
    private final UserStoreRepository userStoreRepository;
    private final DeviceRepository deviceRepository;
    private final StoreRepository storeRepository;
    private final AuthorityService authorityService;
    private final PolicyGate policyGate;

    public RealtimeStoreResolver(UserRepository userRepository, UserStoreRepository userStoreRepository, DeviceRepository deviceRepository,
            StoreRepository storeRepository, AuthorityService authorityService, PolicyGate policyGate) {
        this.userRepository = userRepository;
        this.userStoreRepository = userStoreRepository;
        this.deviceRepository = deviceRepository;
        this.storeRepository = storeRepository;
        this.authorityService = authorityService;
        this.policyGate = policyGate;
    }

    @Transactional(readOnly = true)
    public Connection identify(JwtUtil.JwtUser jwt, Long sentStoreId) {
        User user = jwt.email() == null ? null : userRepository.findByEmail(jwt.email()).filter(User::isActive).orElse(null);
        Set<Long> memberOf = user == null ? Set.of() : new HashSet<>(userStoreRepository.findActiveStoreIdsByUserId(user.getId()));
        boolean globalAccess = isOwner(jwt.email());
        Long rawDeviceStore = deviceStore(jwt.terminalId());
        // Intersect deviceStore with user's active store memberships (mirrors StoreAccessService.deviceStorePermittedForCaller)
        // so a Store A user on a Store B terminal cannot receive Store B live WS events.
        Long deviceStore = (rawDeviceStore != null && (globalAccess || memberOf.isEmpty() || memberOf.contains(rawDeviceStore)))
                ? rawDeviceStore : null;
        Long only = onlyStoreId();

        if (sentStoreId != null) {
            boolean allowed = deviceStore != null ? deviceStore.equals(sentStoreId)
                    : memberOf.contains(sentStoreId) || sentStoreId.equals(only) || globalAccess;
            if (!allowed) {
                policyGate.logViolationDurably(PolicyGate.Rule.STORE_SCOPE_VIOLATION, sentStoreId, null, null,
                        "realtime feed: " + jwt.email() + " asked for store " + sentStoreId + " which they may not use");
                if (policyGate.enforcing()) {
                    return new Connection(null, "sent store refused");
                }
            }
            return new Connection(sentStoreId, "sent");
        }
        if (deviceStore != null) {
            return new Connection(deviceStore, "device");
        }
        if (rawDeviceStore != null && !globalAccess && !memberOf.isEmpty()) {
            policyGate.logViolationDurably(PolicyGate.Rule.STORE_SCOPE_VIOLATION, rawDeviceStore, null, null,
                    "realtime feed: " + jwt.email() + " has no membership for device store " + rawDeviceStore);
            if (policyGate.enforcing()) {
                return new Connection(null, "device store refused");
            }
        }
        // an OWNER, or a user of every store, on a screen that is not fixed to a store: watches all of them (decision 23)
        if (globalAccess || (!memberOf.isEmpty() && memberOf.containsAll(storeRepository.findAll().stream().map(Store::getId).toList()))) {
            return new Connection(null, "all stores", true);
        }
        if (memberOf.size() == 1) {
            return new Connection(memberOf.iterator().next(), "membership");
        }
        if (only != null) {
            return new Connection(only, "only store");
        }
        return new Connection(null, memberOf.isEmpty() ? "no store" : "several stores");
    }

    /** True when the token was issued to a device a manager terminated: its live feed is refused. */
    @Transactional(readOnly = true)
    public boolean isTerminated(String terminalId) {
        return terminalId != null && !terminalId.isBlank()
                && deviceRepository.findByTerminalId(terminalId.trim()).filter(d -> !d.isActive()).isPresent();
    }

    private Long deviceStore(String terminalId) {
        if (terminalId == null || terminalId.isBlank()) {
            return null;
        }
        Device device = deviceRepository.findByTerminalId(terminalId.trim()).orElse(null);
        if (device == null || !device.isActive()) {
            return null;
        }
        Register register = device.getRegister();
        if (register == null) {
            // a waiter phone / kitchen screen: the store top management assigned it, if any
            return device.getStore() == null ? null : device.getStore().getId();
        }
        if (!register.isActive() || register.getStore() == null) {
            return null;
        }
        return register.getStore().getId();
    }

    private Long onlyStoreId() {
        List<Store> stores = storeRepository.findAll();
        return stores.size() == 1 ? stores.get(0).getId() : null;
    }

    /** May this user see every store's events? They hold SYSTEM_GLOBAL_ACCESS (a permission, not a role name). */
    private boolean isOwner(String email) {
        return email != null && authorityService.snapshot(email).permissions().contains(com.kaknnea.pos.security.AuthConstants.SYSTEM_GLOBAL_ACCESS);
    }
}
