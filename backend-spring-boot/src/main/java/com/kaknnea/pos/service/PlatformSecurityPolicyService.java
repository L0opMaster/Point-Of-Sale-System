package com.kaknnea.pos.service;

import com.kaknnea.pos.domain.BusinessSettings;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.BusinessSettingsRepository;
import com.kaknnea.pos.repository.UserRepository;
import com.kaknnea.pos.util.SecurityUtil;
import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.util.LinkedHashMap;
import java.util.Map;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.transaction.support.TransactionSynchronization;
import org.springframework.transaction.support.TransactionSynchronizationManager;

/**
 * Super-Admin-controlled runtime security & flexibility policies (V221 + V222).
 *
 * <ul>
 *   <li>When a {@code business_settings} override column is {@code NULL}, falls back to the corresponding
 *       {@code app.security.*} config property so deploying never silently weakens existing defaults.</li>
 *   <li>Caches the resolved snapshot with a short 30-second TTL so request filters avoid per-request DB hits
 *       while multi-instance deployments converge automatically.</li>
 *   <li>Updates the in-memory cache strictly {@code afterCommit} so rolled-back transactions cannot poison memory.</li>
 * </ul>
 */
@Service
public class PlatformSecurityPolicyService {

    static final Duration CACHE_TTL = Duration.ofSeconds(30);

    public record PolicySnapshot(
            boolean requireDevicePlacement,
            boolean requireDeviceRegisterBinding,
            boolean showPosDeviceControls,
            boolean requireDeviceSecret,
            String source) {
        public Map<String, Object> toMap() {
            Map<String, Object> map = new LinkedHashMap<>();
            map.put("requireDevicePlacement", requireDevicePlacement);
            map.put("requireDeviceRegisterBinding", requireDeviceRegisterBinding);
            map.put("showPosDeviceControls", showPosDeviceControls);
            map.put("requireDeviceSecret", requireDeviceSecret);
            map.put("source", source);
            return Map.copyOf(map);
        }
    }

    private record CachedPolicy(PolicySnapshot snapshot, Instant expiresAt) {}

    private final BusinessSettingsRepository businessSettingsRepository;
    private final AuditService auditService;
    private final UserRepository userRepository;
    private final boolean defaultRequireDevicePlacement;
    private final boolean defaultRequireDeviceRegisterBinding;
    private final boolean defaultShowPosDeviceControls;
    private final boolean defaultRequireDeviceSecret;
    private final Clock clock;
    private volatile CachedPolicy cachedPolicy;

    @Autowired
    public PlatformSecurityPolicyService(
            BusinessSettingsRepository businessSettingsRepository,
            @Autowired(required = false) AuditService auditService,
            @Autowired(required = false) UserRepository userRepository,
            @Value("${app.security.require-device-placement:false}") boolean defaultRequireDevicePlacement,
            @Value("${app.security.require-device-register-binding:true}") boolean defaultRequireDeviceRegisterBinding,
            @Value("${app.security.show-pos-device-controls:true}") boolean defaultShowPosDeviceControls,
            @Value("${app.security.require-device-secret:false}") boolean defaultRequireDeviceSecret) {
        this(
                businessSettingsRepository,
                auditService,
                userRepository,
                defaultRequireDevicePlacement,
                defaultRequireDeviceRegisterBinding,
                defaultShowPosDeviceControls,
                defaultRequireDeviceSecret,
                Clock.systemUTC());
    }

    PlatformSecurityPolicyService(
            BusinessSettingsRepository businessSettingsRepository,
            AuditService auditService,
            UserRepository userRepository,
            boolean defaultRequireDevicePlacement) {
        this(businessSettingsRepository, auditService, userRepository, defaultRequireDevicePlacement, true, true, false, Clock.systemUTC());
    }

    PlatformSecurityPolicyService(
            BusinessSettingsRepository businessSettingsRepository,
            AuditService auditService,
            UserRepository userRepository,
            boolean defaultRequireDevicePlacement,
            Clock clock) {
        this(businessSettingsRepository, auditService, userRepository, defaultRequireDevicePlacement, true, true, false, clock);
    }

    PlatformSecurityPolicyService(
            BusinessSettingsRepository businessSettingsRepository,
            AuditService auditService,
            UserRepository userRepository,
            boolean defaultRequireDevicePlacement,
            boolean defaultRequireDeviceRegisterBinding,
            boolean defaultShowPosDeviceControls,
            boolean defaultRequireDeviceSecret,
            Clock clock) {
        this.businessSettingsRepository = businessSettingsRepository;
        this.auditService = auditService;
        this.userRepository = userRepository;
        this.defaultRequireDevicePlacement = defaultRequireDevicePlacement;
        this.defaultRequireDeviceRegisterBinding = defaultRequireDeviceRegisterBinding;
        this.defaultShowPosDeviceControls = defaultShowPosDeviceControls;
        this.defaultRequireDeviceSecret = defaultRequireDeviceSecret;
        this.clock = clock;
    }

    public boolean isRequireDevicePlacement() {
        return resolvePolicy().snapshot().requireDevicePlacement();
    }

    public boolean isRequireDeviceRegisterBinding() {
        return resolvePolicy().snapshot().requireDeviceRegisterBinding();
    }

    public boolean isShowPosDeviceControls() {
        return resolvePolicy().snapshot().showPosDeviceControls();
    }

    public boolean isRequireDeviceSecret() {
        return resolvePolicy().snapshot().requireDeviceSecret();
    }

    public PolicySnapshot currentSnapshot() {
        return resolvePolicy().snapshot();
    }

    private CachedPolicy resolvePolicy() {
        Instant now = clock.instant();
        CachedPolicy snap = this.cachedPolicy;
        if (snap != null && now.isBefore(snap.expiresAt())) {
            return snap;
        }
        BusinessSettings settings = businessSettingsRepository.findAll().stream().findFirst().orElse(null);
        PolicySnapshot resolved = fromSettings(settings);
        CachedPolicy fresh = new CachedPolicy(resolved, now.plus(CACHE_TTL));
        this.cachedPolicy = fresh;
        return fresh;
    }

    private PolicySnapshot fromSettings(BusinessSettings settings) {
        Boolean placementRaw = settings != null ? settings.getRequireDevicePlacement() : null;
        Boolean bindingRaw = settings != null ? settings.getRequireDeviceRegisterBinding() : null;
        Boolean controlsRaw = settings != null ? settings.getShowPosDeviceControls() : null;
        Boolean secretRaw = settings != null ? settings.getRequireDeviceSecret() : null;

        boolean placement = placementRaw != null ? placementRaw : defaultRequireDevicePlacement;
        boolean binding = bindingRaw != null ? bindingRaw : defaultRequireDeviceRegisterBinding;
        boolean controls = controlsRaw != null ? controlsRaw : defaultShowPosDeviceControls;
        boolean secret = secretRaw != null ? secretRaw : defaultRequireDeviceSecret;

        boolean anyOverride = placementRaw != null || bindingRaw != null || controlsRaw != null || secretRaw != null;
        String source = anyOverride ? "SUPER_ADMIN_OVERRIDE" : "DEFAULT_CONFIG";
        return new PolicySnapshot(placement, binding, controls, secret, source);
    }

    public void evictCache() {
        this.cachedPolicy = null;
    }

    @Transactional
    public Map<String, Object> setRequireDevicePlacement(boolean enabled) {
        return updatePolicies(Map.of("requireDevicePlacement", enabled));
    }

    @Transactional
    public Map<String, Object> updatePolicies(Map<String, Boolean> updates) {
        if (updates == null || updates.isEmpty()) {
            throw new ApiException("At least one policy field is required");
        }
        BusinessSettings settings = businessSettingsRepository.findAll().stream()
                .findFirst()
                .orElseThrow(() -> new ApiException("Business settings not initialized"));

        PolicySnapshot beforeSnap = fromSettings(settings);
        Map<String, Object> beforeMap = new LinkedHashMap<>(beforeSnap.toMap());

        if (updates.containsKey("requireDevicePlacement")) {
            settings.setRequireDevicePlacement(updates.get("requireDevicePlacement"));
        }
        if (updates.containsKey("requireDeviceRegisterBinding")) {
            settings.setRequireDeviceRegisterBinding(updates.get("requireDeviceRegisterBinding"));
        }
        if (updates.containsKey("showPosDeviceControls")) {
            settings.setShowPosDeviceControls(updates.get("showPosDeviceControls"));
        }
        if (updates.containsKey("requireDeviceSecret")) {
            settings.setRequireDeviceSecret(updates.get("requireDeviceSecret"));
        }
        businessSettingsRepository.save(settings);

        PolicySnapshot afterSnap = fromSettings(settings);
        Runnable applyCache = () -> this.cachedPolicy =
                new CachedPolicy(afterSnap, clock.instant().plus(CACHE_TTL));
        if (TransactionSynchronizationManager.isSynchronizationActive()) {
            TransactionSynchronizationManager.registerSynchronization(new TransactionSynchronization() {
                @Override
                public void afterCommit() {
                    applyCache.run();
                }
            });
        } else {
            applyCache.run();
        }

        if (auditService != null) {
            String email = SecurityUtil.currentUsername();
            User actor = (userRepository != null && email != null)
                    ? userRepository.findByEmail(email).orElse(null)
                    : null;
            Map<String, Object> afterMap = new LinkedHashMap<>(afterSnap.toMap());
            auditService.logPlatform(
                    actor,
                    "PLATFORM_SECURITY_POLICY_UPDATED",
                    "BusinessSettings",
                    String.valueOf(settings.getId()),
                    beforeMap,
                    afterMap);
        }
        return afterSnap.toMap();
    }

    public Map<String, Object> getPolicy() {
        return resolvePolicy().snapshot().toMap();
    }
}
