package com.kaknnea.pos.controller;

import com.kaknnea.pos.domain.Permission;
import com.kaknnea.pos.dto.PageResponse;
import com.kaknnea.pos.repository.PermissionRepository;
import com.kaknnea.pos.security.InfrastructurePermissions;
import com.kaknnea.pos.security.RoleConstants;
import com.kaknnea.pos.service.FeatureModuleService;
import com.kaknnea.pos.util.RoleUtil;
import java.util.Comparator;
import java.util.List;
import java.util.Locale;
import java.util.Set;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

@RestController
@RequestMapping("/api/permissions")
public class PermissionController {
    private final PermissionRepository permissionRepository;
    @Autowired(required = false)
    private FeatureModuleService featureModuleService;

    public PermissionController(PermissionRepository permissionRepository) {
        this.permissionRepository = permissionRepository;
    }

    @GetMapping
    // the catalogue is also what the role editor lists, so editing a role reads it too
    @PreAuthorize("hasAnyAuthority('PERM_ROLES_CATALOG_VIEW', 'PERM_ROLES_PERMISSIONS_EDIT')")
    public Object list(
            @RequestParam(required = false) Integer page,
            @RequestParam(defaultValue = "25") int size,
            @RequestParam(required = false) String q,
            @RequestParam(required = false) String module) {
        boolean superAdmin = RoleUtil.hasRole(RoleConstants.SUPER_ADMIN);
        Set<String> unlockedInfra = featureModuleService == null ? Set.of() : featureModuleService.selfServicePermissions();
        String needle = q == null ? "" : q.trim().toLowerCase(Locale.ROOT);
        String moduleFilter = module == null ? "" : module.trim().toUpperCase(Locale.ROOT);

        List<Permission> filtered = permissionRepository.findAll().stream()
                .filter(p -> {
                    if (superAdmin || featureModuleService == null) {
                        return true;
                    }
                    if (!featureModuleService.isPermissionAllowed(p.getName())) {
                        return false;
                    }
                    return !InfrastructurePermissions.contains(p.getName()) || unlockedInfra.contains(p.getName());
                })
                .filter(p -> {
                    if (moduleFilter.isEmpty()) {
                        return true;
                    }
                    String m = FeatureModuleService.moduleForPermission(p.getName());
                    if ("CORE".equals(moduleFilter)) {
                        return m == null;
                    }
                    return moduleFilter.equals(m);
                })
                .filter(p -> needle.isEmpty()
                        || (p.getName() != null && p.getName().toLowerCase(Locale.ROOT).contains(needle))
                        || (p.getDescription() != null && p.getDescription().toLowerCase(Locale.ROOT).contains(needle)))
                .sorted(Comparator.comparing(Permission::getName, String.CASE_INSENSITIVE_ORDER))
                .toList();

        if (page != null) {
            return PageResponse.slice(filtered, page, size);
        }
        return filtered;
    }
}
