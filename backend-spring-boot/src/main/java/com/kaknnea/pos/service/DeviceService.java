package com.kaknnea.pos.service;

import com.kaknnea.pos.domain.Device;
import com.kaknnea.pos.domain.Register;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.dto.DeviceDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.DeviceRepository;
import com.kaknnea.pos.repository.RegisterRepository;
import com.kaknnea.pos.repository.ShiftRepository;
import com.kaknnea.pos.repository.StoreRepository;
import com.kaknnea.pos.repository.UserRepository;
import com.kaknnea.pos.security.DeviceContextFilter;
import com.kaknnea.pos.security.StoreAccessService;
import com.kaknnea.pos.util.SecurityUtil;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.security.access.AccessDeniedException;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.context.request.RequestContextHolder;
import org.springframework.web.context.request.ServletRequestAttributes;

import java.util.List;
import java.util.Map;

/**
 * Device -> Register -> Store. A device is bound to at most one register (devices.register_id) and a register
 * has at most one device. Binding is an explicit, authorized, audited operation; it is never a side effect of
 * logging in or of a request header.
 */
@Service
public class DeviceService {

    private final DeviceRepository deviceRepository;
    private final RegisterRepository registerRepository;
    private final ShiftRepository shiftRepository;
    private final UserRepository userRepository;
    private final AuditService auditService;
    private final StoreAccessService storeAccessService;
    private final StoreRepository storeRepository;

    /** Optional (a service built by hand in a unit test has none): tells the live WebSocket registry which sockets to end. */
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private org.springframework.context.ApplicationEventPublisher events;

    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private PlatformSecurityPolicyService platformSecurityPolicyService;

    public DeviceService(DeviceRepository deviceRepository, RegisterRepository registerRepository,
            ShiftRepository shiftRepository, UserRepository userRepository, AuditService auditService,
            StoreAccessService storeAccessService, StoreRepository storeRepository) {
        this.deviceRepository = deviceRepository;
        this.registerRepository = registerRepository;
        this.shiftRepository = shiftRepository;
        this.userRepository = userRepository;
        this.auditService = auditService;
        this.storeAccessService = storeAccessService;
        this.storeRepository = storeRepository;
    }

    /**
     * The devices the caller may see. A device belongs to a store through its register while it holds one, else through the store assigned
     * to it (see {@link #effectiveStore}), so:
     * <ul>
     *   <li>a caller with all-stores access (top management) sees every device - including those that belong to no store - or, with
     *       {@code storeId}, only that store's;</li>
     *   <li>anyone else sees only the devices of their own store(s) and never one that belongs to none; a {@code storeId} that is not theirs
     *       is a 403 (in every policy mode, like a report's store filter).</li>
     * </ul>
     */
    @Transactional(readOnly = true)
    public List<DeviceDtos.DeviceResponse> list(Long storeId) {
        StoreAccessService.ReadScope scope = storeAccessService.resolveReadScope(storeId);
        List<Device> devices;
        if (scope.allStores()) {
            devices = deviceRepository.findAllByOrderByIdAsc();
        } else if (scope.storeIds().isEmpty()) {
            devices = List.of();
        } else {
            devices = deviceRepository.findByEffectiveStoreIdIn(scope.storeIds());
        }
        return devices.stream().map(this::toResponse).toList();
    }

    /** The store a device belongs to: its register's while it holds one, else the store assigned to it; null when neither. */
    private static Store effectiveStore(Device device) {
        Register register = device.getRegister();
        return register != null ? register.getStore() : device.getStore();
    }

    /** Gives a device a name people recognise ("Front counter", "Terrace phone"). Same store rule as {@link #terminate}. */
    @Transactional
    public DeviceDtos.DeviceResponse create(DeviceDtos.CreateDeviceRequest request) {
        String name = request.getName() == null ? "" : request.getName().trim();
        if (name.isEmpty()) {
            throw new ApiException("A device name is required");
        }
        String terminalId = request.getTerminalId() == null ? "" : request.getTerminalId().trim();
        if (terminalId.isEmpty()) {
            do {
                terminalId = "POS-" + java.util.UUID.randomUUID().toString().substring(0, 8).toUpperCase(java.util.Locale.ROOT);
            } while (deviceRepository.findByTerminalId(terminalId).isPresent());
        } else if (deviceRepository.findByTerminalId(terminalId).isPresent()) {
            throw new ApiException("Terminal ID '" + terminalId + "' already exists");
        }

        Device device = new Device();
        device.setTerminalId(terminalId);
        device.setName(name);
        device.setActive(true);

        if (request.getRegisterId() != null) {
            Register target = registerRepository.findById(request.getRegisterId()).orElse(null);
            if (!storeAccessService.hasAllStoresAccess()) {
                if (target == null) {
                    throw new AccessDeniedException("Not authorized for this store");
                }
                storeAccessService.requireStoreAccess(target.getStore().getId());
            }
            if (target == null) {
                throw new ApiException("Register not found");
            }
            if (!target.isActive()) {
                throw new ApiException("This register is inactive and cannot be bound");
            }
            if (!shiftRepository.findByRegisterIdAndStatusIn(target.getId(), ShiftResolver.ACTIVE_STATUSES).isEmpty()) {
                throw new ApiException("Cannot bind to register " + target.getCode()
                        + ": it has an active shift (open, or waiting for manager approval). Close the shift first.");
            }
            deviceRepository.findByRegisterId(target.getId()).ifPresent(other -> {
                throw new ApiException("Register " + target.getCode() + " is already bound to device " + other.getTerminalId());
            });
            if (request.getStoreId() != null && !request.getStoreId().equals(target.getStore().getId())) {
                throw new ApiException("Selected store does not match the register's store");
            }
            device.setRegister(target);
            device.setStore(null);
        } else if (request.getStoreId() != null) {
            if (!storeAccessService.hasAllStoresAccess()) {
                storeAccessService.requireStoreAccess(request.getStoreId());
            }
            Store store = storeRepository.findById(request.getStoreId())
                    .orElseThrow(() -> new ApiException("Store not found"));
            device.setStore(store);
        } else if (!storeAccessService.hasAllStoresAccess()) {
            StoreAccessService.ReadScope scope = storeAccessService.resolveReadScope(null);
            if (scope.storeIds().isEmpty()) {
                throw new AccessDeniedException("Not authorized for this store");
            }
            Long defaultStoreId = scope.storeIds().iterator().next();
            Store store = storeRepository.findById(defaultStoreId)
                    .orElseThrow(() -> new ApiException("Store not found"));
            device.setStore(store);
        }

        Device saved;
        try {
            saved = deviceRepository.saveAndFlush(device);
        } catch (DataIntegrityViolationException e) {
            throw new ApiException("Could not create device (duplicate terminal ID or register binding)");
        }
        User actor = userRepository.findByEmail(SecurityUtil.currentUsername()).orElse(null);
        auditService.log(actor, "DEVICE_CREATE", "Device", String.valueOf(saved.getId()),
                Map.of(),
                Map.of("terminalId", saved.getTerminalId(),
                        "name", saved.getName(),
                        "storeId", effectiveStore(saved) == null ? "" : effectiveStore(saved).getId(),
                        "registerId", saved.getRegister() == null ? "" : saved.getRegister().getId()));
        return toResponse(saved);
    }

    /** Deletes a device when it has no active shift and is not the caller's own terminal. */
    @Transactional
    public void delete(Long deviceId) {
        Device device = requireManageable(deviceId);
        if (device.getTerminalId().equals(currentTerminalId())) {
            throw new ApiException("You cannot delete the device you are signed in on");
        }
        Register held = device.getRegister();
        if (held != null) {
            requireNoActiveShift(held, "deleted");
        }
        String terminalId = device.getTerminalId();
        String name = device.getName() == null ? "" : device.getName();
        Long registerId = held == null ? null : held.getId();
        Store store = effectiveStore(device);
        Long storeId = store == null ? null : store.getId();

        endLiveFeed(device, "Device deleted");
        deviceRepository.delete(device);
        deviceRepository.flush();

        User actor = userRepository.findByEmail(SecurityUtil.currentUsername()).orElse(null);
        auditService.log(actor, "DEVICE_DELETE", "Device", String.valueOf(deviceId),
                Map.of("terminalId", terminalId, "name", name,
                        "storeId", storeId == null ? "" : storeId,
                        "registerId", registerId == null ? "" : registerId),
                Map.of());
    }

    /** Gives a device a name people recognise ("Front counter", "Terrace phone"). Same store rule as {@link #terminate}. */
    @Transactional
    public DeviceDtos.DeviceResponse rename(Long deviceId, DeviceDtos.RenameDeviceRequest request) {
        Device device = requireManageable(deviceId);
        String name = request.getName() == null ? "" : request.getName().trim();
        if (name.isEmpty()) {
            throw new ApiException("A device name is required");
        }
        String before = device.getName();
        device.setName(name);
        Device saved = deviceRepository.saveAndFlush(device);
        User actor = userRepository.findByEmail(SecurityUtil.currentUsername()).orElse(null);
        auditService.log(actor, "DEVICE_RENAME", "Device", String.valueOf(saved.getId()),
                Map.of("terminalId", saved.getTerminalId(), "name", before == null ? "" : before),
                Map.of("terminalId", saved.getTerminalId(), "name", name));
        return toResponse(saved);
    }

    /**
     * Revokes a device: it is marked inactive, so from now on none of its requests is accepted (see {@code DeviceContextFilter}), it
     * cannot sign in again (see {@code AuthService}) and it no longer receives live updates; and the register it held is freed so
     * another device can take it. The caller needs a terminate permission (checked on the endpoint) AND the device's store (top
     * management: any). Idempotent.
     *
     * <p>Never blocked by an open shift: a lost or stolen device must be locked out at once. The shift stays open on its register for a
     * manager to reconcile, and its id is written to the audit entry. The device keeps its store (see {@link #effectiveStore}), so the
     * branch that owned it still sees it - terminated - after the register is freed. Only top management can reinstate it.
     * Refused only for the device the caller is signed in on.
     */
    @Transactional
    public DeviceDtos.DeviceResponse terminate(Long deviceId) {
        Device device = requireManageable(deviceId);
        if (!device.isActive()) {
            return toResponse(device);
        }
        if (device.getTerminalId().equals(currentTerminalId())) {
            throw new ApiException("You cannot terminate the device you are signed in on");
        }
        Register held = device.getRegister();
        List<Long> openShiftIds = held == null ? List.of()
                : shiftRepository.findByRegisterIdAndStatusIn(held.getId(), ShiftResolver.ACTIVE_STATUSES).stream()
                        .map(shift -> shift.getId()).toList();
        device.setStore(effectiveStore(device));
        device.setActive(false);
        device.setRegister(null);
        device.setSecretHash(null);
        device.setSecretIssuedAt(null);
        Device saved = deviceRepository.saveAndFlush(device);
        User actor = userRepository.findByEmail(SecurityUtil.currentUsername()).orElse(null);
        auditService.log(actor, "DEVICE_TERMINATE", "Device", String.valueOf(saved.getId()),
                Map.of("terminalId", saved.getTerminalId(), "active", true, "registerId", held == null ? "" : held.getId()),
                Map.of("terminalId", saved.getTerminalId(), "active", false, "registerId", "", "openShiftIds", openShiftIds));
        // its live feed ends as soon as this commits (a rolled-back termination ends nothing)
        com.kaknnea.pos.websocket.LiveSessionRevocationEvent.publish(events,
                com.kaknnea.pos.websocket.LiveSessionRevocationEvent.forTerminal(saved.getTerminalId(), "Device terminated"));
        return toResponse(saved);
    }

    /**
     * Lets a terminated device sign in again. Top management only (all-stores access, on top of the endpoint's permission). It comes back
     * bound to no register - its store is remembered - so a system administrator assigns a register again before it can sell. Idempotent.
     */
    @Transactional
    public DeviceDtos.DeviceResponse reinstate(Long deviceId) {
        requireAllStores();
        Device device = deviceRepository.findById(deviceId).orElseThrow(() -> new ApiException("Device not found"));
        if (device.isActive()) {
            return toResponse(device);
        }
        device.setActive(true);
        Device saved = deviceRepository.saveAndFlush(device);
        User actor = userRepository.findByEmail(SecurityUtil.currentUsername()).orElse(null);
        auditService.log(actor, "DEVICE_REINSTATE", "Device", String.valueOf(saved.getId()),
                Map.of("terminalId", saved.getTerminalId(), "active", false),
                Map.of("terminalId", saved.getTerminalId(), "active", true));
        return toResponse(saved);
    }

    /**
     * Puts a device that holds no register - a waiter phone, a kitchen screen - in a store, so that store's managers see and manage it.
     * Top management only. A device that holds a register is in that register's store: unbind it first. Audited.
     */
    @Transactional
    public DeviceDtos.DeviceResponse assignStore(Long deviceId, DeviceDtos.AssignStoreRequest request) {
        requireAllStores();
        Device device = deviceRepository.findById(deviceId).orElseThrow(() -> new ApiException("Device not found"));
        Store store = storeRepository.findById(request.getStoreId()).orElseThrow(() -> new ApiException("Store not found"));
        if (device.getRegister() != null) {
            throw new ApiException("This device belongs to " + device.getRegister().getStore().getName()
                    + " through its register " + device.getRegister().getCode() + "; unbind it from the register first");
        }
        Store before = device.getStore();
        if (before != null && before.getId().equals(store.getId())) {
            return toResponse(device);
        }
        device.setStore(store);
        Device saved = deviceRepository.saveAndFlush(device);
        User actor = userRepository.findByEmail(SecurityUtil.currentUsername()).orElse(null);
        auditService.log(actor, "DEVICE_ASSIGN_STORE", "Device", String.valueOf(saved.getId()),
                Map.of("terminalId", saved.getTerminalId(), "storeId", before == null ? "" : before.getId()),
                Map.of("terminalId", saved.getTerminalId(), "storeId", store.getId()));
        endLiveFeed(saved, "Device moved to another store");
        return toResponse(saved);
    }

    /**
     * A device whose register or store just changed keeps the old store's live feed until it reconnects, so its sockets are closed
     * (after this transaction commits); the app reconnects and the handshake works out the new store.
     */
    private void endLiveFeed(Device device, String reason) {
        com.kaknnea.pos.websocket.LiveSessionRevocationEvent.publish(events,
                com.kaknnea.pos.websocket.LiveSessionRevocationEvent.forTerminal(device.getTerminalId(), reason));
    }

    /** Top management only; anyone else is refused before the device is even looked up. */
    private void requireAllStores() {
        if (!storeAccessService.hasAllStoresAccess()) {
            throw new AccessDeniedException("Only top management may do this");
        }
    }

    /**
     * Who may bind {@code device} to {@code target}. Top management: anyone to anywhere. Anyone else needs BOTH:
     * <ul>
     *   <li>the register's store - strictly ({@link StoreAccessService#requireStoreAccess}: a 403 in every policy mode), so a branch manager
     *       cannot put a device on another branch's register; and</li>
     *   <li>the device's current store, when it has one (its register's, else the one assigned to it) - so a branch manager cannot take
     *       another branch's terminal, even with {@code allowStoreChange}. A device that belongs to no store yet (a new tablet) may be bound
     *       by whoever manages the register's store.</li>
     * </ul>
     * Decided before existence: a caller who is not top management gets a 403 for a device or register that does not exist, so ids cannot be probed.
     */
    private void requireBindScope(Device device, Register target) {
        if (storeAccessService.hasAllStoresAccess()) {
            return;
        }
        if (device == null || target == null) {
            throw new AccessDeniedException("Not authorized for this store");
        }
        storeAccessService.requireStoreAccess(target.getStore().getId());
        Store current = effectiveStore(device);
        if (current != null && !storeAccessService.canUseStore(current.getId())) {
            throw new AccessDeniedException("Not authorized for this store");
        }
    }

    /**
     * The device, if the caller may manage it: top management any device; anyone else only one that belongs to a store they may use (its
     * register's, else the one assigned to it) - a device that belongs to no store is for top management only. Authorization is decided
     * before existence, so "no such device" cannot be used to probe ids.
     */
    private Device requireManageable(Long deviceId) {
        Device device = deviceRepository.findById(deviceId).orElse(null);
        boolean all = storeAccessService.hasAllStoresAccess();
        if (device == null) {
            if (!all) {
                throw new AccessDeniedException("Not authorized for this store");
            }
            throw new ApiException("Device not found");
        }
        if (!all) {
            Store store = effectiveStore(device);
            if (store == null || !storeAccessService.canUseStore(store.getId())) {
                throw new AccessDeniedException("Not authorized for this store");
            }
        }
        return device;
    }

    private String currentTerminalId() {
        if (RequestContextHolder.getRequestAttributes() instanceof ServletRequestAttributes attrs) {
            return (String) attrs.getRequest().getAttribute(DeviceContextFilter.TERMINAL_ATTRIBUTE);
        }
        return null;
    }

    /** The calling device as the backend sees it (from the login claim or the transition header). */
    @Transactional(readOnly = true)
    public DeviceDtos.CurrentDeviceResponse current() {
        DeviceDtos.CurrentDeviceResponse response = new DeviceDtos.CurrentDeviceResponse();
        String terminalId = currentTerminalId();
        response.setTerminalId(terminalId);
        response.setRequireDevicePlacement(platformSecurityPolicyService != null
                && platformSecurityPolicyService.isRequireDevicePlacement());
        response.setRequireRegisterBinding(platformSecurityPolicyService == null
                || platformSecurityPolicyService.isRequireDeviceRegisterBinding());
        if (terminalId != null) {
            deviceRepository.findByTerminalId(terminalId).filter(Device::isActive).ifPresent(device -> {
                response.setKnownDevice(true);
                response.setBound(device.getRegister() != null);
                response.setDevice(toResponse(device));
            });
        }
        return response;
    }

    /** Self-service bind: binds ONLY the caller's own current device to a register in a store they may use. */
    @Transactional
    public DeviceDtos.DeviceResponse bindCurrent(DeviceDtos.BindRegisterRequest request) {
        String terminalId = currentTerminalId();
        if (terminalId == null || terminalId.isBlank()) {
            throw new ApiException("This session has no terminal identity to bind");
        }
        Device device = deviceRepository.findByTerminalId(terminalId)
                .filter(Device::isActive)
                .orElseThrow(() -> new ApiException("Current device is not active"));
        return bind(device.getId(), request);
    }

    /** Self-service unbind: frees ONLY the caller's own current device from its register. */
    @Transactional
    public DeviceDtos.DeviceResponse unbindCurrent() {
        String terminalId = currentTerminalId();
        if (terminalId == null || terminalId.isBlank()) {
            throw new ApiException("This session has no terminal identity to unbind");
        }
        Device device = deviceRepository.findByTerminalId(terminalId)
                .filter(Device::isActive)
                .orElseThrow(() -> new ApiException("Current device is not active"));
        return unbind(device.getId());
    }

    /**
     * Binds a device to a register. The endpoint's permission is not enough: the caller must also be allowed on the register's store, and
     * must not be taking a device that belongs to another store (see {@link #requireBindScope}). Top management binds anywhere.
     */
    @Transactional
    public DeviceDtos.DeviceResponse bind(Long deviceId, DeviceDtos.BindRegisterRequest request) {
        Device device = deviceRepository.findById(deviceId).orElse(null);
        Register target = registerRepository.findById(request.getRegisterId()).orElse(null);
        requireBindScope(device, target);
        if (device == null) {
            throw new ApiException("Device not found");
        }
        if (!device.isActive()) {
            throw new ApiException("Terminated devices cannot be bound to a register");
        }
        if (target == null) {
            throw new ApiException("Register not found");
        }
        if (!target.isActive()) {
            throw new ApiException("This register is inactive and cannot be bound");
        }
        Register previous = device.getRegister();
        if (previous != null && previous.getId().equals(target.getId())) {
            return toResponse(device); // already bound there
        }
        // A shift left open on a register (its device was terminated, replaced, lost) belongs to the cashier who opened it: a device bound
        // now would find that shift through the register and sell and take cash under it. A manager closes (or force-closes) the shift first.
        if (!shiftRepository.findByRegisterIdAndStatusIn(target.getId(), ShiftResolver.ACTIVE_STATUSES).isEmpty()) {
            throw new ApiException("Cannot bind to register " + target.getCode()
                    + ": it has an active shift (open, or waiting for manager approval). Close the shift first.");
        }
        if (previous != null) {
            requireNoActiveShift(previous, "rebound");
            boolean otherStore = !previous.getStore().getId().equals(target.getStore().getId());
            if (otherStore && !Boolean.TRUE.equals(request.getAllowStoreChange())) {
                throw new ApiException("This device belongs to " + previous.getStore().getName() + "; moving it to "
                        + target.getStore().getName() + " must be requested explicitly (allowStoreChange)");
            }
        }
        deviceRepository.findByRegisterId(target.getId()).ifPresent(other -> {
            if (!other.getId().equals(device.getId())) {
                throw new ApiException("Register " + target.getCode() + " is already bound to device "
                        + other.getTerminalId());
            }
        });
        device.setRegister(target);
        device.setStore(null); // from now on the register's store is the device's store
        return save(device, previous, target);
    }

    /** Frees a device's register. The caller must be allowed on the device's store (top management: any), like renaming or terminating it. */
    @Transactional
    public DeviceDtos.DeviceResponse unbind(Long deviceId) {
        Device device = requireManageable(deviceId);
        Register previous = device.getRegister();
        if (previous == null) {
            return toResponse(device);
        }
        requireNoActiveShift(previous, "unbound");
        device.setStore(previous.getStore());
        device.setRegister(null);
        return save(device, previous, null);
    }

    /**
     * Frees a register that another device holds. The caller needs a terminate permission (checked on the endpoint) AND the
     * register's store: an owner / system admin / all-stores caller, or a caller who may use that store. An active shift on the
     * register blocks it exactly as for a normal unbind. Idempotent: a register nobody holds releases nothing.
     */
    @Transactional
    public DeviceDtos.ForceUnbindResponse forceUnbindRegister(Long registerId) {
        Register register = registerRepository.findById(registerId).orElse(null);
        if (register == null) {
            requireGlobalAccessOrThrowDenied();
            throw new ApiException("Register not found");
        }
        Long storeId = register.getStore().getId();
        requireTerminateScope(storeId);
        DeviceDtos.ForceUnbindResponse response = new DeviceDtos.ForceUnbindResponse();
        response.setStoreId(storeId);
        response.setRegisterId(registerId);
        List<Device> held = deviceRepository.findByRegisterId(registerId).map(List::of).orElse(List.of());
        if (!held.isEmpty()) {
            requireNoActiveShift(register, "unbound");
            release(held, response);
        }
        return response;
    }

    /**
     * Frees every device of a store. All or nothing: when any of the store's registers has an active shift nothing is released,
     * so a half-released store never happens.
     */
    @Transactional
    public DeviceDtos.ForceUnbindResponse forceUnbindStore(Long storeId) {
        requireTerminateScope(storeId);
        DeviceDtos.ForceUnbindResponse response = new DeviceDtos.ForceUnbindResponse();
        response.setStoreId(storeId);
        List<Device> held = deviceRepository.findByRegisterStoreIdOrderByIdAsc(storeId);
        for (Device d : held) {
            requireNoActiveShift(d.getRegister(), "unbound");
        }
        release(held, response);
        return response;
    }

    private void release(List<Device> devices, DeviceDtos.ForceUnbindResponse response) {
        User actor = userRepository.findByEmail(SecurityUtil.currentUsername()).orElse(null);
        Map<Device, Long> before = new java.util.LinkedHashMap<>();
        for (Device d : devices) {
            before.put(d, d.getRegister().getId());
            d.setRegister(null);
        }
        deviceRepository.saveAllAndFlush(devices);
        before.forEach((d, registerId) -> {
            auditService.log(actor, "DEVICE_FORCE_UNBIND", "Device", String.valueOf(d.getId()),
                    Map.of("terminalId", d.getTerminalId(), "registerId", registerId),
                    Map.of("terminalId", d.getTerminalId(), "registerId", ""));
            response.getTerminalIds().add(d.getTerminalId());
            endLiveFeed(d, "Device unbound from its register");
        });
        response.setUnboundCount(devices.size());
    }

    /** Authorization is decided before existence so "no such register" cannot be used to probe ids. */
    private void requireGlobalAccessOrThrowDenied() {
        if (!storeAccessService.hasAllStoresAccess()) {
            throw new AccessDeniedException("Not authorized for this store");
        }
    }

    private void requireTerminateScope(Long storeId) {
        if (!storeAccessService.hasAllStoresAccess() && !storeAccessService.canUseStore(storeId)) {
            throw new AccessDeniedException("Not authorized for this store");
        }
    }

    /** A drawer in use must not change hands under its shift: no unbind/rebind while the register is active. */
    private void requireNoActiveShift(Register register, String verb) {
        if (!shiftRepository.findByRegisterIdAndStatusIn(register.getId(), ShiftResolver.ACTIVE_STATUSES).isEmpty()) {
            throw new ApiException("This device cannot be " + verb + " while register " + register.getCode()
                    + " has an active shift (open, or waiting for manager approval)");
        }
    }

    private DeviceDtos.DeviceResponse save(Device device, Register previous, Register next) {
        Device saved;
        try {
            saved = deviceRepository.saveAndFlush(device);
        } catch (DataIntegrityViolationException e) {
            throw new ApiException("That register is already bound to another device");
        }
        User actor = userRepository.findByEmail(SecurityUtil.currentUsername()).orElse(null);
        String action = next == null ? "DEVICE_REGISTER_UNBIND" : "DEVICE_REGISTER_BIND";
        auditService.log(actor, action, "Device", String.valueOf(saved.getId()),
                Map.of("terminalId", saved.getTerminalId(), "registerId", previous == null ? "" : previous.getId()),
                Map.of("terminalId", saved.getTerminalId(), "registerId", next == null ? "" : next.getId()));
        endLiveFeed(saved, next == null ? "Device unbound from its register" : "Device bound to another register");
        return toResponse(saved);
    }

    private DeviceDtos.DeviceResponse toResponse(Device device) {
        DeviceDtos.DeviceResponse r = new DeviceDtos.DeviceResponse();
        r.setDeviceId(device.getId());
        r.setTerminalId(device.getTerminalId());
        r.setName(device.getName());
        r.setActive(device.isActive());
        r.setStatus(device.isActive() ? "ACTIVE" : "TERMINATED");
        r.setEnrolled(device.isEnrolled());
        r.setLastSeenAt(device.getLastSeenAt());
        User last = device.getUser();
        if (last != null) {
            r.setLastUserName(last.getFullName() != null && !last.getFullName().isBlank() ? last.getFullName() : last.getEmail());
        }
        Store store = effectiveStore(device);
        if (store != null) {
            r.setStoreId(store.getId());
            r.setStoreName(store.getName());
        }
        Register register = device.getRegister();
        if (register != null) {
            r.setInUse(device.isActive()
                    && !shiftRepository.findByRegisterIdAndStatusIn(register.getId(), ShiftResolver.ACTIVE_STATUSES).isEmpty());
            DeviceDtos.RegisterSummary s = new DeviceDtos.RegisterSummary();
            s.setId(register.getId());
            s.setCode(register.getCode());
            s.setName(register.getName());
            s.setStoreId(register.getStore().getId());
            s.setStoreName(register.getStore().getName());
            s.setActive(register.isActive());
            r.setRegister(s);
        }
        return r;
    }
}
