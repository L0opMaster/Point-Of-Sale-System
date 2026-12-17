package com.kaknnea.pos.controller;

import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.service.PlatformSecurityPolicyService;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;

/**
 * Vendor-only ({@code ROLE_SUPER_ADMIN}) runtime security & flexibility policy switches ({@code /api/platform/security-policy}).
 */
@RestController
@RequestMapping("/api/platform/security-policy")
@PreAuthorize("hasRole('SUPER_ADMIN')")
public class PlatformSecurityPolicyController {

    private static final List<String> ALLOWED_FIELDS = List.of(
            "requireDevicePlacement",
            "requireDeviceRegisterBinding",
            "showPosDeviceControls",
            "requireDeviceSecret");

    private final PlatformSecurityPolicyService policyService;

    public PlatformSecurityPolicyController(PlatformSecurityPolicyService policyService) {
        this.policyService = policyService;
    }

    @GetMapping
    public Map<String, Object> get() {
        return policyService.getPolicy();
    }

    @PutMapping
    public Map<String, Object> update(@RequestBody Map<String, Object> body) {
        if (body == null || body.isEmpty()) {
            throw new ApiException("At least one boolean policy field is required");
        }
        Map<String, Boolean> updates = new LinkedHashMap<>();
        for (String field : ALLOWED_FIELDS) {
            if (body.containsKey(field)) {
                Object val = body.get(field);
                if (!(val instanceof Boolean enabled)) {
                    throw new ApiException("Field '" + field + "' must be a boolean");
                }
                updates.put(field, enabled);
            }
        }
        if (updates.isEmpty()) {
            throw new ApiException("At least one valid policy field is required: " + String.join(", ", ALLOWED_FIELDS));
        }
        return policyService.updatePolicies(updates);
    }
}
