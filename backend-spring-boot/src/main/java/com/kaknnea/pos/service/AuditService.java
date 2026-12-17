package com.kaknnea.pos.service;

import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.kaknnea.pos.config.CacheConfig;
import com.kaknnea.pos.domain.AuditLog;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.dto.AuditLogDtos;
import com.kaknnea.pos.dto.PageResponse;
import com.kaknnea.pos.repository.AuditLogRepository;
import com.kaknnea.pos.repository.UserRepository;
import com.kaknnea.pos.security.RoleConstants;
import com.kaknnea.pos.security.StoreAccessService;
import com.kaknnea.pos.util.RoleUtil;
import com.kaknnea.pos.util.SecurityUtil;
import jakarta.annotation.PreDestroy;
import jakarta.persistence.criteria.Predicate;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.cache.annotation.Cacheable;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.PageRequest;
import org.springframework.data.domain.Sort;
import org.springframework.data.jpa.domain.Specification;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.Instant;
import java.time.temporal.ChronoUnit;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import com.github.benmanes.caffeine.cache.Cache;
import com.github.benmanes.caffeine.cache.Caffeine;
import java.util.concurrent.ArrayBlockingQueue;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.ThreadPoolExecutor;
import java.util.concurrent.TimeUnit;

@Service
public class AuditService {
    private static final Logger log = LoggerFactory.getLogger(AuditService.class);

    public static final String SCOPE_PLATFORM = "PLATFORM";
    public static final String SCOPE_CLIENT = "CLIENT";

    private final AuditLogRepository auditLogRepository;
    private final ObjectMapper objectMapper;

    /** Bounded daemon executor (max 2,048 queued events) so high-traffic bursts never OOM or block HTTP callers. */
    private final ExecutorService asyncWriter = new ThreadPoolExecutor(
            1, 2, 30L, TimeUnit.SECONDS,
            new ArrayBlockingQueue<>(2048),
            r -> {
                Thread t = new Thread(r, "audit-log-writer");
                t.setDaemon(true);
                return t;
            },
            new ThreadPoolExecutor.DiscardOldestPolicy());

    /** Short-lived bounded cache mapping actor email -> userId to avoid a SELECT users query on every HTTP audit write. */
    private final Cache<String, Long> actorIdCache = Caffeine.newBuilder()
            .maximumSize(1000)
            .expireAfterWrite(10, TimeUnit.MINUTES)
            .build();

    @Autowired(required = false) private UserRepository userRepository;
    @Autowired(required = false) private FeatureModuleService featureModuleService;
    @Autowired(required = false) private StoreAccessService storeAccess;
    @Autowired(required = false) private JdbcTemplate jdbc;

    @org.springframework.beans.factory.annotation.Value("${app.audit.retention-days-get:30}")
    private int retentionDaysGet = 30;

    @org.springframework.beans.factory.annotation.Value("${app.audit.retention-days-mutations:365}")
    private int retentionDaysMutations = 365;

    public AuditService(AuditLogRepository auditLogRepository, ObjectMapper objectMapper) {
        this.auditLogRepository = auditLogRepository;
        this.objectMapper = objectMapper;
    }

    @PreDestroy
    public void shutdown() {
        asyncWriter.shutdown();
    }

    /**
     * Nightly batched retention cleanup so high-volume GET audit logs never bloat MySQL unboundedly.
     * Deletes at most 5,000 rows per run to avoid long table locks.
     */
    @org.springframework.scheduling.annotation.Scheduled(cron = "0 30 3 * * *")
    public void purgeExpiredAuditLogs() {
        if (jdbc == null) return;
        try {
            java.sql.Timestamp getCutoff = java.sql.Timestamp.from(Instant.now().minus(Math.max(1, retentionDaysGet), ChronoUnit.DAYS));
            java.sql.Timestamp mutCutoff = java.sql.Timestamp.from(Instant.now().minus(Math.max(7, retentionDaysMutations), ChronoUnit.DAYS));
            int deletedGet = jdbc.update("delete from audit_logs where http_method = 'GET' and created_at < ? limit 5000", getCutoff);
            int deletedMut = jdbc.update("delete from audit_logs where (http_method is null or http_method <> 'GET') and created_at < ? limit 5000", mutCutoff);
            if (deletedGet > 0 || deletedMut > 0) {
                log.info("Audit retention purge removed {} GET rows and {} mutation rows", deletedGet, deletedMut);
            }
        } catch (Exception ex) {
            log.debug("Audit retention purge skipped: {}", ex.getMessage());
        }
    }

    /** Existing domain audit entry point — enriched with scope & actor metadata automatically. */
    public void log(User actor, String action, String entity, String entityId, Object before, Object after) {
        boolean isSuperAdmin = actor != null
                ? actor.getRoles().stream().anyMatch(r -> RoleConstants.SUPER_ADMIN.equals(r.getName()))
                : RoleUtil.hasRole(RoleConstants.SUPER_ADMIN);
        writeEntry(actor, action, entity, entityId, before, after,
                isSuperAdmin ? SCOPE_PLATFORM : SCOPE_CLIENT,
                isSuperAdmin ? null : resolveCurrentStoreId());
    }

    /** Vendor-only audit entry point — unconditionally isolated in {@code PLATFORM} tier so tenants never see it. */
    public void logPlatform(User actor, String action, String entity, String entityId, Object before, Object after) {
        writeEntry(actor, action, entity, entityId, before, after, SCOPE_PLATFORM, null);
    }

    private void writeEntry(User actor, String action, String entity, String entityId,
                            Object before, Object after, String scope, Long storeId) {
        AuditLog entry = new AuditLog();
        entry.setActor(actor);
        if (actor != null) {
            entry.setActorEmail(actor.getEmail());
            boolean hasSuperAdmin = actor.getRoles().stream()
                    .anyMatch(r -> RoleConstants.SUPER_ADMIN.equals(r.getName()));
            String primaryRole = hasSuperAdmin
                    ? RoleConstants.SUPER_ADMIN
                    : actor.getRoles().stream().map(r -> r.getName()).findFirst().orElse(null);
            entry.setActorRole(primaryRole);
        } else {
            entry.setActorEmail(SecurityUtil.currentUsername());
            if (SCOPE_PLATFORM.equals(scope) || RoleUtil.hasRole(RoleConstants.SUPER_ADMIN)) {
                entry.setActorRole(RoleConstants.SUPER_ADMIN);
            }
        }
        entry.setScope(scope);
        entry.setAction(truncate(action, 50));
        entry.setEntity(truncate(entity, 60));
        entry.setEntityId(truncate(entityId, 60));
        entry.setStoreId(storeId);
        entry.setBeforeJson(toJson(before));
        entry.setAfterJson(toJson(after));
        auditLogRepository.save(entry);
    }

    private static final java.util.Set<String> ALLOWED_CLIENT_ACTIONS = java.util.Set.of(
            "CLIENT_EVENT", "BARCODE_SCANNER_CONNECTED", "BARCODE_SCANNER_DISCONNECTED",
            "CUSTOMER_SCREEN_CONNECTED", "CUSTOMER_SCREEN_DISCONNECTED",
            "DEVICE_PAIRED", "DEVICE_UNPAIRED", "PRINTER_CONNECTED", "PRINTER_ERROR");

    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private com.kaknnea.pos.security.StoreAccessService storeAccessService;

    private Long resolveCurrentStoreId() {
        if (storeAccessService == null) {
            return null;
        }
        try {
            Long trusted = storeAccessService.trustedStoreId();
            if (trusted != null) {
                return trusted;
            }
            var permitted = storeAccessService.permittedStoreIds();
            if (permitted != null && permitted.size() == 1) {
                return permitted.iterator().next();
            }
        } catch (Exception ignored) {
        }
        return null;
    }

    /** Async non-blocking writer called by AuditLogInterceptor for every HTTP trigger (GET, POST, PUT, PATCH, DELETE). */
    public void recordHttpEventAsync(
            String scope,
            String sourceApp,
            String actorEmail,
            String actorRole,
            Long storeId,
            String terminalId,
            String ipAddress,
            String httpMethod,
            String requestPath,
            int statusCode,
            String action,
            String entity,
            String entityId,
            String summary) {
        asyncWriter.submit(() -> {
            try {
                AuditLog entry = new AuditLog();
                entry.setScope(scope != null ? scope : SCOPE_CLIENT);
                entry.setSourceApp(truncate(sourceApp, 40));
                entry.setActorEmail(truncate(actorEmail, 150));
                entry.setActorRole(truncate(actorRole, 40));
                if (actorEmail != null && userRepository != null) {
                    Long cachedId = actorIdCache.getIfPresent(actorEmail);
                    if (cachedId != null) {
                        entry.setActor(userRepository.getReferenceById(cachedId));
                    } else {
                        userRepository.findByEmail(actorEmail).ifPresent(u -> {
                            actorIdCache.put(actorEmail, u.getId());
                            entry.setActor(u);
                        });
                    }
                }
                entry.setStoreId(storeId);
                entry.setTerminalId(truncate(terminalId, 80));
                entry.setIpAddress(truncate(ipAddress, 64));
                entry.setHttpMethod(truncate(httpMethod, 10));
                entry.setRequestPath(truncate(requestPath, 255));
                entry.setStatusCode(statusCode);
                entry.setAction(truncate(action, 50));
                entry.setEntity(truncate(entity, 60));
                entry.setEntityId(truncate(entityId, 60));
                entry.setSummary(truncate(summary, 500));
                entry.setCreatedAt(Instant.now());
                auditLogRepository.save(entry);
            } catch (Exception ex) {
                log.debug("Failed to persist async audit entry: {}", ex.getMessage());
            }
        });
    }

    /** Records local relay client events (e.g. BARCODE_SCANNER / CUSTOMER_SCREEN connect/disconnect via POS Desktop). */
    @Transactional
    public AuditLogDtos.AuditLogResponse recordClientEvent(AuditLogDtos.ClientAuditEventRequest req, String ipAddress) {
        String email = SecurityUtil.currentUsername();
        User actor = (email != null && userRepository != null) ? userRepository.findByEmail(email).orElse(null) : null;
        String role = actor != null
                ? actor.getRoles().stream().map(r -> r.getName()).findFirst().orElse(null)
                : null;
        AuditLog entry = new AuditLog();
        entry.setActor(actor);
        entry.setActorEmail(truncate(email, 150));
        entry.setActorRole(truncate(role, 40));
        entry.setScope(RoleConstants.SUPER_ADMIN.equals(role) ? SCOPE_PLATFORM : SCOPE_CLIENT);
        String normalizedAction = req.getAction() != null ? req.getAction().trim().toUpperCase(Locale.ROOT) : "CLIENT_EVENT";
        if (!ALLOWED_CLIENT_ACTIONS.contains(normalizedAction)) {
            throw new com.kaknnea.pos.exception.ApiException("Unsupported client audit event action: " + normalizedAction);
        }
        Long trustedStoreId = resolveCurrentStoreId();
        Long effectiveStoreId = trustedStoreId;
        if (effectiveStoreId == null && req.getStoreId() != null && storeAccessService != null
                && (storeAccessService.hasAllStoresAccess() || storeAccessService.canUseStore(req.getStoreId()))) {
            effectiveStoreId = req.getStoreId();
        }
        entry.setSourceApp(truncate(req.getSourceApp() != null ? req.getSourceApp().toUpperCase(Locale.ROOT) : "POS_DESKTOP", 40));
        entry.setAction(truncate(normalizedAction, 50));
        entry.setEntity(truncate(req.getEntity() != null ? req.getEntity() : "DEVICE", 60));
        entry.setEntityId(truncate(req.getEntityId(), 60));
        entry.setStoreId(effectiveStoreId);
        entry.setIpAddress(truncate(ipAddress, 64));
        entry.setHttpMethod("EVENT");
        entry.setStatusCode(200);
        entry.setSummary(truncate(req.getSummary(), 500));
        entry.setCreatedAt(Instant.now());
        return toResponse(auditLogRepository.save(entry));
    }

    /** SUPER_ADMIN Platform Audit Log query — sees BOTH PLATFORM and CLIENT records with full filters. */
    @Transactional(readOnly = true)
    public PageResponse<AuditLogDtos.AuditLogResponse> searchPlatform(
            String scope, String httpMethod, String sourceApp, Long storeId,
            String action, String entity, String q, Instant from, Instant to, int page, int size) {
        return runSearch(scope, null, httpMethod, sourceApp, storeId, action, entity, q, from, to, page, size);
    }

    /**
     * Client Activity Audit Log query (Option C — Hybrid):
     * 1. Strictly scoped to {@code scope = 'CLIENT'} (never PLATFORM or SUPER_ADMIN rows).
     * 2. Automatically enforces {@code created_at >= enabledSince(AUDIT_LOGS)} (purchase/activation date cutoff).
     * 3. Automatically store-scoped: OWNER/SYSTEM_ADMIN see all stores; MANAGER sees only their assigned stores.
     */
    @Transactional(readOnly = true)
    public PageResponse<AuditLogDtos.AuditLogResponse> searchClient(
            String httpMethod, String sourceApp, Long storeId,
            String action, String entity, String q, Instant from, Instant to, int page, int size) {
        Instant cutoff = featureModuleService != null ? featureModuleService.enabledSince(FeatureModuleService.AUDIT_LOGS) : null;
        Instant effectiveFrom = from;
        if (cutoff != null && (effectiveFrom == null || effectiveFrom.isBefore(cutoff))) {
            effectiveFrom = cutoff;
        }
        Set<Long> allowedStores = null;
        if (storeAccess != null && !storeAccess.hasAllStoresAccess()) {
            allowedStores = storeAccess.usableStoreIds();
            if (allowedStores.isEmpty()) {
                return PageResponse.slice(List.of(), page, size);
            }
        }
        return runSearch(SCOPE_CLIENT, allowedStores, httpMethod, sourceApp, storeId, action, entity, q, effectiveFrom, to, page, size);
    }

    /** Short 30s cached summary counts for the SUPER_ADMIN Platform Audit dashboard. */
    @Cacheable(value = CacheConfig.AUDIT_SUMMARY, key = "'platform24h'")
    @Transactional(readOnly = true)
    public AuditLogDtos.AuditSummaryResponse platformSummary() {
        AuditLogDtos.AuditSummaryResponse resp = new AuditLogDtos.AuditSummaryResponse();
        Instant since = Instant.now().minus(24, ChronoUnit.HOURS);
        java.sql.Timestamp ts = java.sql.Timestamp.from(since);
        Map<String, Long> byApp = new LinkedHashMap<>();
        Map<String, Long> byMethod = new LinkedHashMap<>();
        long total = 0, platform = 0, client = 0;
        if (jdbc != null) {
            try {
                for (Map<String, Object> r : jdbc.queryForList(
                        "select scope, count(*) as cnt from audit_logs where created_at >= ? group by scope", ts)) {
                    long c = ((Number) r.get("cnt")).longValue();
                    total += c;
                    if (SCOPE_PLATFORM.equalsIgnoreCase(String.valueOf(r.get("scope")))) platform += c;
                    else client += c;
                }
                for (Map<String, Object> r : jdbc.queryForList(
                        "select coalesce(source_app, 'UNKNOWN') as app, count(*) as cnt from audit_logs where created_at >= ? group by coalesce(source_app, 'UNKNOWN') order by cnt desc", ts)) {
                    byApp.put(String.valueOf(r.get("app")), ((Number) r.get("cnt")).longValue());
                }
                for (Map<String, Object> r : jdbc.queryForList(
                        "select coalesce(http_method, 'DOMAIN') as m, count(*) as cnt from audit_logs where created_at >= ? group by coalesce(http_method, 'DOMAIN') order by cnt desc", ts)) {
                    byMethod.put(String.valueOf(r.get("m")), ((Number) r.get("cnt")).longValue());
                }
            } catch (Exception ignored) {
                // minimal test schema fallback
            }
        }
        resp.setTotalLast24h(total);
        resp.setPlatformLast24h(platform);
        resp.setClientLast24h(client);
        resp.setBySourceApp(byApp);
        resp.setByHttpMethod(byMethod);
        return resp;
    }

    private PageResponse<AuditLogDtos.AuditLogResponse> runSearch(
            String scope, Set<Long> allowedStores, String httpMethod, String sourceApp, Long storeId,
            String action, String entity, String q, Instant from, Instant to, int page, int size) {
        int safePage = Math.max(page, 0);
        int safeSize = Math.min(Math.max(size, 1), 100);
        Specification<AuditLog> spec = (root, query, cb) -> {
            List<Predicate> preds = new ArrayList<>();
            if (scope != null && !scope.isBlank() && !"ALL".equalsIgnoreCase(scope)) {
                preds.add(cb.equal(root.get("scope"), scope.trim().toUpperCase(Locale.ROOT)));
                if (SCOPE_CLIENT.equalsIgnoreCase(scope)) {
                    // Defense in depth: never expose SUPER_ADMIN actor activity in CLIENT view
                    preds.add(cb.or(
                            cb.isNull(root.get("actorRole")),
                            cb.notEqual(root.get("actorRole"), RoleConstants.SUPER_ADMIN)
                    ));
                }
            }
            if (allowedStores != null) {
                preds.add(root.get("storeId").in(allowedStores));
            }
            if (storeId != null) {
                preds.add(cb.equal(root.get("storeId"), storeId));
            }
            if (httpMethod != null && !httpMethod.isBlank() && !"ALL".equalsIgnoreCase(httpMethod)) {
                preds.add(cb.equal(root.get("httpMethod"), httpMethod.trim().toUpperCase(Locale.ROOT)));
            }
            if (sourceApp != null && !sourceApp.isBlank() && !"ALL".equalsIgnoreCase(sourceApp)) {
                preds.add(cb.equal(root.get("sourceApp"), sourceApp.trim().toUpperCase(Locale.ROOT)));
            }
            if (action != null && !action.isBlank()) {
                preds.add(cb.like(cb.upper(root.get("action")), "%" + action.trim().toUpperCase(Locale.ROOT) + "%"));
            }
            if (entity != null && !entity.isBlank()) {
                preds.add(cb.like(cb.upper(root.get("entity")), "%" + entity.trim().toUpperCase(Locale.ROOT) + "%"));
            }
            if (from != null) {
                preds.add(cb.greaterThanOrEqualTo(root.get("createdAt"), from));
            }
            if (to != null) {
                preds.add(cb.lessThanOrEqualTo(root.get("createdAt"), to));
            }
            if (q != null && !q.isBlank()) {
                String pattern = "%" + q.trim().toLowerCase(Locale.ROOT) + "%";
                preds.add(cb.or(
                        cb.like(cb.lower(root.get("actorEmail")), pattern),
                        cb.like(cb.lower(root.get("action")), pattern),
                        cb.like(cb.lower(root.get("entity")), pattern),
                        cb.like(cb.lower(root.get("requestPath")), pattern),
                        cb.like(cb.lower(root.get("summary")), pattern)
                ));
            }
            return cb.and(preds.toArray(new Predicate[0]));
        };
        Page<AuditLog> result = auditLogRepository.findAll(
                spec, PageRequest.of(safePage, safeSize, Sort.by(Sort.Direction.DESC, "createdAt", "id")));
        return PageResponse.from(result.map(this::toResponse));
    }

    private AuditLogDtos.AuditLogResponse toResponse(AuditLog a) {
        AuditLogDtos.AuditLogResponse r = new AuditLogDtos.AuditLogResponse();
        r.setId(a.getId());
        r.setScope(a.getScope());
        r.setSourceApp(a.getSourceApp());
        if (a.getActor() != null) {
            r.setActorId(a.getActor().getId());
            r.setActorName(a.getActor().getFullName());
            r.setActorEmail(a.getActorEmail() != null ? a.getActorEmail() : a.getActor().getEmail());
        } else {
            r.setActorEmail(a.getActorEmail());
        }
        r.setActorRole(a.getActorRole());
        r.setStoreId(a.getStoreId());
        r.setTerminalId(a.getTerminalId());
        r.setIpAddress(a.getIpAddress());
        r.setHttpMethod(a.getHttpMethod());
        r.setRequestPath(a.getRequestPath());
        r.setStatusCode(a.getStatusCode());
        r.setAction(a.getAction());
        r.setEntity(a.getEntity());
        r.setEntityId(a.getEntityId());
        r.setSummary(a.getSummary());
        r.setBeforeJson(a.getBeforeJson());
        r.setAfterJson(a.getAfterJson());
        r.setCreatedAt(a.getCreatedAt());
        return r;
    }

    private String toJson(Object value) {
        if (value == null) return null;
        try {
            return objectMapper.writeValueAsString(value);
        } catch (JsonProcessingException e) {
            return null;
        }
    }

    private static String truncate(String s, int max) {
        if (s == null) return null;
        return s.length() <= max ? s : s.substring(0, max);
    }
}
