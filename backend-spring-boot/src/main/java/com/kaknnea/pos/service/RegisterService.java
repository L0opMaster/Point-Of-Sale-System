package com.kaknnea.pos.service;

import com.kaknnea.pos.domain.Register;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.dto.RegisterDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.RegisterRepository;
import com.kaknnea.pos.repository.ShiftRepository;
import com.kaknnea.pos.repository.StoreRepository;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.List;

@Service
public class RegisterService {

    private final RegisterRepository registerRepository;
    private final StoreRepository storeRepository;
    private final ShiftRepository shiftRepository;

    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private com.kaknnea.pos.repository.DeviceRepository deviceRepository;

    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private com.kaknnea.pos.security.StoreAccessService storeAccess;

    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private AuditService auditService;

    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private com.kaknnea.pos.repository.UserRepository userRepository;

    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private org.springframework.context.ApplicationEventPublisher events;

    public RegisterService(RegisterRepository registerRepository, StoreRepository storeRepository,
            ShiftRepository shiftRepository) {
        this.registerRepository = registerRepository;
        this.storeRepository = storeRepository;
        this.shiftRepository = shiftRepository;
    }

    @Transactional(readOnly = true)
    public List<RegisterDtos.RegisterResponse> list(Long storeId) {
        List<Register> rows;
        if (storeAccess != null) {
            com.kaknnea.pos.security.StoreAccessService.ReadScope scope = storeAccess.resolveReadScope(storeId);
            if (scope.allStores()) {
                rows = registerRepository.findAllByOrderByStoreIdAscCodeAsc();
            } else if (scope.storeIds().isEmpty()) {
                rows = List.of();
            } else if (scope.storeIds().size() == 1) {
                rows = registerRepository.findByStoreIdOrderByCodeAsc(scope.storeIds().iterator().next());
            } else {
                rows = registerRepository.findAllByOrderByStoreIdAscCodeAsc().stream()
                        .filter(r -> r.getStore() != null && scope.storeIds().contains(r.getStore().getId()))
                        .toList();
            }
        } else {
            rows = storeId == null
                    ? registerRepository.findAllByOrderByStoreIdAscCodeAsc()
                    : registerRepository.findByStoreIdOrderByCodeAsc(storeId);
        }
        return rows.stream().map(this::toResponse).toList();
    }

    @Transactional
    public RegisterDtos.RegisterResponse create(RegisterDtos.CreateRegisterRequest request) {
        boolean allStores = storeAccess == null || storeAccess.hasAllStoresAccess();
        if (!allStores) {
            storeAccess.requireStoreAccess(request.getStoreId());
        }
        Store store = storeRepository.findById(request.getStoreId())
                .orElseThrow(() -> new ApiException("Store not found"));
        String code = request.getCode().trim();
        if (registerRepository.findByStoreIdAndCodeIgnoreCase(store.getId(), code).isPresent()) {
            throw new ApiException("Register code '" + code + "' already exists in this store");
        }
        Register register = new Register();
        register.setStore(store);
        register.setCode(code);
        register.setName(request.getName().trim());
        return toResponse(registerRepository.save(register));
    }

    @Transactional
    public RegisterDtos.RegisterResponse update(Long id, RegisterDtos.UpdateRegisterRequest request) {
        boolean allStores = storeAccess == null || storeAccess.hasAllStoresAccess();
        Register register = registerRepository.findById(id).orElse(null);
        if (register == null) {
            if (!allStores) {
                throw new org.springframework.security.access.AccessDeniedException("Not authorized for this store");
            }
            throw new ApiException("Register not found");
        }
        if (!allStores && register.getStore() != null) {
            storeAccess.requireStoreAccess(register.getStore().getId());
        }
        if (request.getName() != null && !request.getName().isBlank()) {
            register.setName(request.getName().trim());
        }
        if (request.getActive() != null) {
            if (!request.getActive() && isInUse(register.getId())) {
                throw new ApiException("Cannot deactivate a register while a shift is open on it");
            }
            register.setActive(request.getActive());
        }
        return toResponse(registerRepository.save(register));
    }

    @Transactional
    public void delete(Long id) {
        Register register = registerRepository.findById(id).orElse(null);
        boolean allStores = storeAccess == null || storeAccess.hasAllStoresAccess();
        if (register == null) {
            if (!allStores) {
                throw new org.springframework.security.access.AccessDeniedException("Not authorized for this store");
            }
            throw new ApiException("Register not found");
        }
        Long storeId = register.getStore().getId();
        if (!allStores) {
            storeAccess.requireStoreAccess(storeId);
        }
        if (isInUse(register.getId())) {
            throw new ApiException("Cannot delete register " + register.getCode() + " while a shift is open on it");
        }
        if (shiftRepository.existsByRegisterId(register.getId())) {
            throw new ApiException("Register " + register.getCode()
                    + " has shift history and cannot be deleted; deactivate it instead");
        }
        if (deviceRepository != null) {
            deviceRepository.findByRegisterId(register.getId()).ifPresent(device -> {
                device.setStore(register.getStore());
                device.setRegister(null);
                deviceRepository.saveAndFlush(device);
                if (events != null) {
                    com.kaknnea.pos.websocket.LiveSessionRevocationEvent.publish(events,
                            com.kaknnea.pos.websocket.LiveSessionRevocationEvent.forTerminal(
                                    device.getTerminalId(), "Register deleted"));
                }
            });
        }
        String code = register.getCode();
        String name = register.getName();
        registerRepository.delete(register);
        registerRepository.flush();
        if (auditService != null) {
            com.kaknnea.pos.domain.User actor = userRepository == null
                    ? null
                    : userRepository.findByEmail(com.kaknnea.pos.util.SecurityUtil.currentUsername()).orElse(null);
            auditService.log(actor, "REGISTER_DELETE", "Register", String.valueOf(id),
                    java.util.Map.of("storeId", storeId, "code", code, "name", name),
                    java.util.Map.of());
        }
    }

    /**
     * The register a new shift opens on: the one NAMED (it must exist, be active and belong to {@code store}). Nothing is picked on the
     * caller's behalf - not a store's only register, and no "MAIN" register is created: a request that names no register comes from a
     * device that is not bound to one, and is refused with {@code DEVICE_NOT_REGISTERED}.
     */
    @Transactional(readOnly = true)
    public Register resolveForOpen(Store store, Long registerId) {
        if (registerId == null) {
            throw new com.kaknnea.pos.exception.DeviceNotRegisteredException();
        }
        Register register = registerRepository.findById(registerId)
                .orElseThrow(() -> new ApiException("Register not found"));
        if (!register.isActive()) {
            throw new ApiException("This register is inactive");
        }
        if (!register.getStore().getId().equals(store.getId())) {
            throw new ApiException("This register belongs to a different store");
        }
        return register;
    }

    /**
     * Flexible / Easy Mode (V222): resolves an available active register in {@code store} (preferring {@code MAIN})
     * or auto-provisions {@code MAIN} / {@code POS-N} when none is free, so non-technical clients can open shifts
     * without manually creating or binding registers.
     */
    @Transactional
    public Register resolveOrProvisionDefaultForOpen(Store store) {
        List<Register> active = registerRepository.findByStoreIdAndActiveTrueOrderByCodeAsc(store.getId());
        for (Register r : active) {
            if ("MAIN".equalsIgnoreCase(r.getCode()) && !isInUse(r.getId())) {
                return r;
            }
        }
        for (Register r : active) {
            if (!isInUse(r.getId())) {
                return r;
            }
        }
        String code = registerRepository.findByStoreIdAndCodeIgnoreCase(store.getId(), "MAIN").isEmpty()
                ? "MAIN"
                : nextAutoRegisterCode(store.getId());
        Register created = new Register();
        created.setStore(store);
        created.setCode(code);
        created.setName("MAIN".equals(code) ? "Main Counter" : "POS Counter " + code.substring(4));
        created.setActive(true);
        return registerRepository.saveAndFlush(created);
    }

    private String nextAutoRegisterCode(Long storeId) {
        int n = 2;
        while (registerRepository.findByStoreIdAndCodeIgnoreCase(storeId, "POS-" + n).isPresent()) {
            n++;
        }
        return "POS-" + n;
    }

    /** The store a register belongs to. */
    @Transactional(readOnly = true)
    /** The register's store id, or null when there is no such register (never throws, so callers can authorize first). */
    public Long storeIdOrNull(Long registerId) {
        return registerRepository.findById(registerId).map(r -> r.getStore().getId()).orElse(null);
    }

    public Long storeIdOf(Long registerId) {
        return registerRepository.findById(registerId).orElseThrow(() -> new ApiException("Register not found"))
                .getStore().getId();
    }

    private boolean isInUse(Long registerId) {
        return !shiftRepository.findByRegisterIdAndStatusIn(registerId, ShiftResolver.ACTIVE_STATUSES).isEmpty();
    }

    private RegisterDtos.RegisterResponse toResponse(Register register) {
        RegisterDtos.RegisterResponse r = new RegisterDtos.RegisterResponse();
        r.setId(register.getId());
        r.setStoreId(register.getStore().getId());
        r.setStoreName(register.getStore().getName());
        r.setCode(register.getCode());
        r.setName(register.getName());
        r.setActive(register.isActive());
        r.setInUse(isInUse(register.getId()));
        if (deviceRepository != null) {
            deviceRepository.findByRegisterId(register.getId()).ifPresent(device -> {
                r.setBoundDeviceId(device.getId());
                r.setBoundDeviceName(device.getName());
                r.setBoundTerminalId(device.getTerminalId());
            });
        }
        return r;
    }
}
