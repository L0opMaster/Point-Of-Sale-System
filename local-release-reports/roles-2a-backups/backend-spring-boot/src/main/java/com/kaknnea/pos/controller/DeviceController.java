package com.kaknnea.pos.controller;

import com.kaknnea.pos.dto.DeviceDtos;
import com.kaknnea.pos.service.DeviceService;
import jakarta.validation.Valid;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;

import java.util.List;

/** Devices and their register binding. Binding is a management operation; any signed-in user may ask who they are. */
@RestController
@RequestMapping("/api/devices")
public class DeviceController {

    private static final String MANAGE = "hasAnyRole('OWNER', 'MANAGER', 'ADMIN') or hasAuthority('PERM_SHIFT_MANAGE')";

    private final DeviceService deviceService;

    public DeviceController(DeviceService deviceService) {
        this.deviceService = deviceService;
    }

    @GetMapping
    @PreAuthorize(MANAGE)
    public List<DeviceDtos.DeviceResponse> list() {
        return deviceService.list();
    }

    @GetMapping("/current")
    @PreAuthorize("isAuthenticated()")
    public DeviceDtos.CurrentDeviceResponse current() {
        return deviceService.current();
    }

    @PutMapping("/{id}/register")
    @PreAuthorize(MANAGE)
    public DeviceDtos.DeviceResponse bind(@PathVariable Long id,
            @Valid @RequestBody DeviceDtos.BindRegisterRequest request) {
        return deviceService.bind(id, request);
    }

    @DeleteMapping("/{id}/register")
    @PreAuthorize(MANAGE)
    public DeviceDtos.DeviceResponse unbind(@PathVariable Long id) {
        return deviceService.unbind(id);
    }
}
