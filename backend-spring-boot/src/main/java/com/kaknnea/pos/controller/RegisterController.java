package com.kaknnea.pos.controller;

import com.kaknnea.pos.dto.DeviceDtos;
import com.kaknnea.pos.security.AuthConstants;
import com.kaknnea.pos.dto.RegisterDtos;
import com.kaknnea.pos.service.DeviceService;
import com.kaknnea.pos.service.RegisterService;
import jakarta.validation.Valid;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;

import java.util.List;

/** Registers (cash drawers). Cashiers read them to pick one when opening a shift; managers maintain them. */
@RestController
@RequestMapping("/api/registers")
public class RegisterController {

    // New granular permission (V193) OR the legacy ones.
    private static final String MANAGE =
            "hasAnyAuthority('PERM_SHIFTS_REGISTERS_MANAGE')";
    /** The registers are listed to the Register (device picker), the shift screens and whoever administers registers or binds devices. */
    private static final String LIST = "hasAnyAuthority('PERM_POS_REGISTER_VIEW', 'PERM_SHIFTS_REGISTERS_VIEW', 'PERM_SHIFTS_CURRENT_VIEW', "
            + "'PERM_SHIFTS_REGISTERS_MANAGE', 'PERM_SHIFTS_REGISTERS_BIND_DEVICE', "
            + AuthConstants.ANY_POS_REGISTER_AUTHORITIES
            + ")";

    private static final String TERMINATE = "hasAnyAuthority('PERM_DEVICE_TERMINATE', 'PERM_DEVICE_TERMINATE_ALL')";

    private final RegisterService registerService;
    private final DeviceService deviceService;

    public RegisterController(RegisterService registerService, DeviceService deviceService) {
        this.registerService = registerService;
        this.deviceService = deviceService;
    }

    @GetMapping
    @PreAuthorize(LIST)
    public List<RegisterDtos.RegisterResponse> list(@RequestParam(required = false) Long storeId) {
        return registerService.list(storeId);
    }

    @PostMapping
    @PreAuthorize(MANAGE)
    public RegisterDtos.RegisterResponse create(@Valid @RequestBody RegisterDtos.CreateRegisterRequest request) {
        return registerService.create(request);
    }

    @PutMapping("/{id}")
    @PreAuthorize(MANAGE)
    public RegisterDtos.RegisterResponse update(@PathVariable Long id,
            @Valid @RequestBody RegisterDtos.UpdateRegisterRequest request) {
        return registerService.update(id, request);
    }

    @DeleteMapping("/{id}")
    @PreAuthorize(MANAGE)
    public void delete(@PathVariable Long id) {
        registerService.delete(id);
    }

    /** Force-unbind: frees this register from whichever POS device holds it, so another device can take it. */
    @PostMapping("/{id}/unbind")
    @PreAuthorize(TERMINATE)
    public DeviceDtos.ForceUnbindResponse unbind(@PathVariable Long id) {
        return deviceService.forceUnbindRegister(id);
    }
}
