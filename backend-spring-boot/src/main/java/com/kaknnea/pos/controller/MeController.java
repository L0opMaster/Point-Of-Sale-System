package com.kaknnea.pos.controller;

import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.dto.AuthDtos;
import com.kaknnea.pos.repository.UserRepository;
import com.kaknnea.pos.security.AuthorityService;
import com.kaknnea.pos.service.SecurityPolicyService;
import com.kaknnea.pos.service.UserStoreService;
import com.kaknnea.pos.util.SecurityUtil;
import java.util.List;
import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.server.ResponseStatusException;

/**
 * GET /api/auth/me: who the server says the caller is RIGHT NOW. Apps call it after a 403 or at start-up to refresh the
 * permissions they keep from login, so a role change needs no new sign-in. No session = 401.
 */
@RestController
@RequestMapping("/api/auth")
public class MeController {

    private final UserRepository userRepository;
    private final AuthorityService authorityService;
    private final SecurityPolicyService policy;
    private final UserStoreService userStoreService;

    /** Optional so hand-built unit-test instances keep working. */
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private com.kaknnea.pos.security.StoreAccessService storeAccess;

    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private com.kaknnea.pos.service.FeatureModuleService featureModuleService;

    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private com.kaknnea.pos.service.PlatformSecurityPolicyService platformSecurityPolicyService;

    public MeController(UserRepository userRepository, AuthorityService authorityService, SecurityPolicyService policy,
            UserStoreService userStoreService) {
        this.userRepository = userRepository;
        this.authorityService = authorityService;
        this.policy = policy;
        this.userStoreService = userStoreService;
    }

    @GetMapping("/me")
    public AuthDtos.MeResponse me() {
        String email = SecurityUtil.currentUsername();
        if (email == null || "anonymousUser".equals(email)) {
            throw new ResponseStatusException(HttpStatus.UNAUTHORIZED, "Not signed in");
        }
        User user = userRepository.findByEmail(email).orElseThrow(() -> new ResponseStatusException(HttpStatus.UNAUTHORIZED, "Not signed in"));
        var snapshot = authorityService.snapshot(email);
        List<String> permissions = List.copyOf(snapshot.permissions());
        AuthDtos.MeResponse me = new AuthDtos.MeResponse();
        me.setId(user.getId());
        me.setEmail(user.getEmail());
        me.setUsername(user.getUsername());
        me.setFullName(user.getFullName());
        me.setRoles(snapshot.roles());
        me.setPermissions(permissions);
        me.setEffectivePermissions(permissions);
        var stores = userStoreService.listMine();
        me.setStores(stores);
        me.setDefaultStoreId(stores.isEmpty() ? null : stores.get(0).getId());
        // Top Management only: the SYSTEM_GLOBAL_ACCESS permission. A one-store database or a membership of every store does not make a
        // branch manager "Top Management" in the app (the store switcher and the store assignment fields follow this flag).
        boolean globalAccess = storeAccess != null && storeAccess.hasSystemGlobalAccess();
        me.setAllStoresAccess(globalAccess);
        me.setBackofficeAccess(globalAccess || snapshot.permissions().contains(com.kaknnea.pos.security.AuthConstants.BACKOFFICE_ACCESS));
        me.setEnforcementMode(policy.mode().name());
        me.setDiscountLimitPercent(policy.discountLimitPercent());
        me.setCashEventLimit(policy.cashEventLimit());
        me.setRefundApprovalLimit(policy.refundApprovalLimit());
        me.setRefundApprovalExempt(com.kaknnea.pos.util.RoleUtil.hasRole("OWNER") || snapshot.roles().contains("OWNER"));
        if (featureModuleService != null) {
            me.setEnabledModules(featureModuleService.enabledModuleKeys());
        }
        if (platformSecurityPolicyService != null) {
            var snap = platformSecurityPolicyService.currentSnapshot();
            if (snap != null) {
                me.setRequireDevicePlacement(snap.requireDevicePlacement());
                me.setRequireDeviceRegisterBinding(snap.requireDeviceRegisterBinding());
                me.setShowPosDeviceControls(snap.showPosDeviceControls());
                me.setRequireDeviceSecret(snap.requireDeviceSecret());
            } else {
                me.setRequireDevicePlacement(platformSecurityPolicyService.isRequireDevicePlacement());
                me.setRequireDeviceRegisterBinding(platformSecurityPolicyService.isRequireDeviceRegisterBinding());
                me.setShowPosDeviceControls(platformSecurityPolicyService.isShowPosDeviceControls());
                me.setRequireDeviceSecret(platformSecurityPolicyService.isRequireDeviceSecret());
            }
        }
        return me;
    }
}
