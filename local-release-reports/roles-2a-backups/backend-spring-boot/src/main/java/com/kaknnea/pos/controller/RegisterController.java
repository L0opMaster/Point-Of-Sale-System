package com.kaknnea.pos.controller;

import com.kaknnea.pos.dto.RegisterDtos;
import com.kaknnea.pos.service.RegisterService;
import jakarta.validation.Valid;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;

import java.util.List;

/** Registers (cash drawers). Cashiers read them to pick one when opening a shift; managers maintain them. */
@RestController
@RequestMapping("/api/registers")
public class RegisterController {

    private static final String MANAGE =
            "hasAnyRole('OWNER', 'MANAGER', 'ADMIN') or hasAnyAuthority('PERM_SHIFT_MANAGE', 'PERM_SETTINGS_MANAGE')";

    private final RegisterService registerService;

    public RegisterController(RegisterService registerService) {
        this.registerService = registerService;
    }

    @GetMapping
    @PreAuthorize("hasAnyAuthority('PERM_POS_SALE', 'PERM_SHIFT_MANAGE', 'PERM_SETTINGS_MANAGE')")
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
}
