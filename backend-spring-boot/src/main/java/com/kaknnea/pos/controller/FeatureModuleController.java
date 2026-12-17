package com.kaknnea.pos.controller;

import com.kaknnea.pos.service.FeatureModuleService;
import java.util.List;
import java.util.Map;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;

/**
 * Vendor-only licensed feature module switches ({@code /api/platform/modules}).
 * Strictly restricted to {@code ROLE_SUPER_ADMIN} — clients (including OWNER and client SYSTEM_ADMIN)
 * receive 403 and can never enable unpaid modules or self-service infrastructure toggles.
 */
@RestController
@RequestMapping("/api/platform/modules")
@PreAuthorize("hasRole('SUPER_ADMIN')")
public class FeatureModuleController {

    private final FeatureModuleService featureModuleService;

    public FeatureModuleController(FeatureModuleService featureModuleService) {
        this.featureModuleService = featureModuleService;
    }

    @GetMapping
    public List<FeatureModuleService.ModuleState> list() {
        return featureModuleService.listAll();
    }

    @PutMapping("/{moduleKey}")
    public List<FeatureModuleService.ModuleState> update(
            @PathVariable String moduleKey,
            @RequestBody Map<String, Object> body) {
        if (body == null || !(body.get("enabled") instanceof Boolean enabled)) {
            throw new com.kaknnea.pos.exception.ApiException("Field 'enabled' (boolean) is required");
        }
        return featureModuleService.setEnabled(moduleKey, enabled);
    }
}
