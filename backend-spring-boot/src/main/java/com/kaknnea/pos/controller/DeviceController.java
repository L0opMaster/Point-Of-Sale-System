package com.kaknnea.pos.controller;

import com.kaknnea.pos.dto.DeviceDtos;
import com.kaknnea.pos.service.DeviceService;
import jakarta.validation.Valid;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;

import java.util.List;

/** Devices: their register binding, a recognisable name, and revoking them. These are management operations; any signed-in user may ask who they are. */
@RestController
@RequestMapping("/api/devices")
public class DeviceController {

    // Granular permissions (V193) only; the legacy fallbacks were purged.
    private static final String BIND = "hasAnyAuthority('PERM_SHIFTS_REGISTERS_BIND_DEVICE')";
    private static final String SELF_BIND = "hasAnyAuthority('PERM_DEVICE_SELF_REGISTER', 'PERM_SHIFTS_REGISTERS_BIND_DEVICE')";
    private static final String RENAME = "hasAnyAuthority('PERM_SHIFTS_REGISTERS_MANAGE', 'PERM_SHIFTS_REGISTERS_BIND_DEVICE')";
    // the same pair the register endpoints use to free a device (V187); the owner and system admin hold both
    private static final String TERMINATE = "hasAnyAuthority('PERM_DEVICE_TERMINATE', 'PERM_DEVICE_TERMINATE_ALL')";
    // Top management only: the permission here, and all-stores access in the service
    private static final String REINSTATE = "hasAnyAuthority('PERM_DEVICE_TERMINATE_ALL')";
    private static final String ASSIGN_STORE = "hasAnyAuthority('PERM_SHIFTS_REGISTERS_BIND_DEVICE')";
    private static final String CREATE = "hasAnyAuthority('PERM_SHIFTS_REGISTERS_MANAGE', 'PERM_SHIFTS_REGISTERS_BIND_DEVICE')";
    private static final String DELETE = "hasAnyAuthority('PERM_SHIFTS_REGISTERS_MANAGE', 'PERM_DEVICE_TERMINATE', 'PERM_DEVICE_TERMINATE_ALL')";
    private static final String LIST = "hasAnyAuthority('PERM_SHIFTS_REGISTERS_VIEW', 'PERM_SHIFTS_REGISTERS_MANAGE', 'PERM_SHIFTS_REGISTERS_BIND_DEVICE')";

    private final DeviceService deviceService;

    public DeviceController(DeviceService deviceService) {
        this.deviceService = deviceService;
    }

    /** Top management: every device, or one store's with {@code storeId}. Anyone else: only the devices of their own store(s). */
    @GetMapping
    @PreAuthorize(LIST)
    public Object list(@RequestParam(required = false) Long storeId,
                       @RequestParam(required = false) String q,
                       @RequestParam(required = false) Integer page,
                       @RequestParam(defaultValue = "25") int size) {
        List<DeviceDtos.DeviceResponse> all = deviceService.list(storeId);
        if (q != null && !q.isBlank()) {
            String needle = q.trim().toLowerCase(java.util.Locale.ROOT);
            all = all.stream().filter(d ->
                    (d.getTerminalId() != null && d.getTerminalId().toLowerCase(java.util.Locale.ROOT).contains(needle))
                            || (d.getName() != null && d.getName().toLowerCase(java.util.Locale.ROOT).contains(needle))
            ).toList();
        }
        return page != null ? com.kaknnea.pos.dto.PageResponse.slice(all, page, size) : all;
    }

    @PostMapping
    @PreAuthorize(CREATE)
    public DeviceDtos.DeviceResponse create(@Valid @RequestBody DeviceDtos.CreateDeviceRequest request) {
        return deviceService.create(request);
    }

    @DeleteMapping("/{id}")
    @PreAuthorize(DELETE)
    public void delete(@PathVariable Long id) {
        deviceService.delete(id);
    }

    @PutMapping("/{id}/name")
    @PreAuthorize(RENAME)
    public DeviceDtos.DeviceResponse rename(@PathVariable Long id, @Valid @RequestBody DeviceDtos.RenameDeviceRequest request) {
        return deviceService.rename(id, request);
    }

    /** Revokes the device (it can no longer sign in or call the API) and frees its register. */
    @PostMapping("/{id}/terminate")
    @PreAuthorize(TERMINATE)
    public DeviceDtos.DeviceResponse terminate(@PathVariable Long id) {
        return deviceService.terminate(id);
    }

    /** Lets a terminated device sign in again; it comes back bound to no register. Top management only. */
    @PostMapping("/{id}/reinstate")
    @PreAuthorize(REINSTATE)
    public DeviceDtos.DeviceResponse reinstate(@PathVariable Long id) {
        return deviceService.reinstate(id);
    }

    /** Puts a device that holds no register (a waiter phone, a kitchen screen) in a store. Top management only. */
    @PutMapping("/{id}/store")
    @PreAuthorize(ASSIGN_STORE)
    public DeviceDtos.DeviceResponse assignStore(@PathVariable Long id, @Valid @RequestBody DeviceDtos.AssignStoreRequest request) {
        return deviceService.assignStore(id, request);
    }

    @GetMapping("/current")
    @PreAuthorize("isAuthenticated()")
    public DeviceDtos.CurrentDeviceResponse current() {
        return deviceService.current();
    }

    /** Self-service bind for the caller's own current device (toggleable per role/user via DEVICE_SELF_REGISTER). */
    @PostMapping("/current/bind")
    @PreAuthorize(SELF_BIND)
    public DeviceDtos.DeviceResponse bindCurrent(@Valid @RequestBody DeviceDtos.BindRegisterRequest request) {
        return deviceService.bindCurrent(request);
    }

    /** Self-service unbind for the caller's own current device. */
    @DeleteMapping("/current/bind")
    @PreAuthorize(SELF_BIND)
    public DeviceDtos.DeviceResponse unbindCurrent() {
        return deviceService.unbindCurrent();
    }

    @PutMapping("/{id}/register")
    @PreAuthorize(BIND)
    public DeviceDtos.DeviceResponse bind(@PathVariable Long id,
            @Valid @RequestBody DeviceDtos.BindRegisterRequest request) {
        return deviceService.bind(id, request);
    }

    @DeleteMapping("/{id}/register")
    @PreAuthorize(BIND)
    public DeviceDtos.DeviceResponse unbind(@PathVariable Long id) {
        return deviceService.unbind(id);
    }
}
