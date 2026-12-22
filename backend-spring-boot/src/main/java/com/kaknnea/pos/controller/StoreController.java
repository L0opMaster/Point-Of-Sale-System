package com.kaknnea.pos.controller;

import com.kaknnea.pos.dto.DeviceDtos;
import com.kaknnea.pos.security.AuthConstants;
import com.kaknnea.pos.dto.StoreDtos;
import com.kaknnea.pos.service.DeviceService;
import com.kaknnea.pos.service.StoreService;
import jakarta.validation.Valid;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;

import java.util.List;

@RestController
@RequestMapping("/api/stores")
public class StoreController {
    /**
     * Creating or editing a store: the PERM_STORE_MANAGE permission, an infrastructure task the SYSTEM_ADMIN role holds by default. An OWNER
     * or a MANAGER may use the stores but not create them.
     */
    private static final String MANAGE_STORES = "hasAuthority('PERM_STORE_MANAGE')";

    private final StoreService storeService;
    private final DeviceService deviceService;

    public StoreController(StoreService storeService, DeviceService deviceService) {
        this.storeService = storeService;
        this.deviceService = deviceService;
    }

    @GetMapping
    @PreAuthorize("hasAnyAuthority('PERM_STORE_MANAGE', 'PERM_USERS_VIEW', 'PERM_USERS_CREATE', 'PERM_USERS_STORES_MANAGE', 'PERM_CATALOG_ITEMS_CREATE', 'PERM_CATALOG_ITEMS_EDIT', "
            + AuthConstants.ANY_POS_REGISTER_AUTHORITIES
            + ", 'PERM_SHIFTS_CURRENT_VIEW', 'PERM_SHIFTS_REGISTERS_VIEW', 'PERM_SHIFTS_REGISTERS_MANAGE', 'PERM_SHIFTS_REGISTERS_BIND_DEVICE', "
            + "'PERM_INV_TRANSFERS_VIEW', 'PERM_INV_STOCK_LEVELS_VIEW', 'PERM_INV_PURCHASES_VIEW', 'PERM_INV_ADJUSTMENTS_VIEW', 'PERM_INV_COUNTS_VIEW', "
            + AuthConstants.ANY_REPORT_VIEW_AUTHORITIES
            + ")")
    public List<StoreDtos.StoreResponse> list() {
        return storeService.list();
    }

    /**
     * Where a transfer may send stock: every store's id and name, nothing else. Guarded by the transfer permission
     * alone (not the broader store-list guard above), and it neither reveals store details nor widens the caller's
     * store memberships - the source store of a transfer is still authorized when it is created / completed.
     */
    @GetMapping("/destinations")
    @PreAuthorize("hasAnyAuthority('PERM_INV_TRANSFERS_CREATE')")
    public List<StoreDtos.StoreDestinationResponse> destinations() {
        return storeService.destinations();
    }

    @PostMapping
    @PreAuthorize(MANAGE_STORES)
    public StoreDtos.StoreResponse create(@Valid @RequestBody StoreDtos.StoreRequest request) {
        return storeService.create(request);
    }

    @PutMapping("/{id}")
    @PreAuthorize(MANAGE_STORES)
    public StoreDtos.StoreResponse update(@PathVariable Long id, @Valid @RequestBody StoreDtos.StoreRequest request) {
        return storeService.update(id, request);
    }

    /** Force-unbind every POS device of a store (all or nothing; refused while any of its registers has an active shift). */
    @PostMapping("/{storeId}/unbind-all-devices")
    @PreAuthorize("hasAuthority('PERM_DEVICE_TERMINATE_ALL')")
    public DeviceDtos.ForceUnbindResponse unbindAllDevices(@PathVariable Long storeId) {
        return deviceService.forceUnbindStore(storeId);
    }
}
