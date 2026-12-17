package com.kaknnea.pos.security;

import com.kaknnea.pos.service.AuditService;
import com.kaknnea.pos.util.RoleUtil;
import com.kaknnea.pos.util.SecurityUtil;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import java.util.Locale;
import org.springframework.security.core.Authentication;
import org.springframework.security.core.GrantedAuthority;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.stereotype.Component;
import org.springframework.web.servlet.HandlerInterceptor;

/**
 * Full-trigger HTTP Audit Interceptor: captures EVERY trigger (GET, POST, PUT, PATCH, DELETE)
 * across {@code /api/**}, tagging scope ({@code PLATFORM} vs {@code CLIENT}), originating app
 * ({@code X-Client-App}), store, IP, status code, entity, and entityId asynchronously with zero
 * added latency to live POS/Admin/QR traffic.
 *
 * <p>Skips {@code OPTIONS}, {@code /actuator/**}, and {@code GET /api/audit-logs*} /
 * {@code GET /api/platform/audit-logs*} so viewing or paging the audit log never self-logs.
 */
@Component
public class AuditLogInterceptor implements HandlerInterceptor {

    public static final String CLIENT_APP_HEADER = "X-Client-App";

    private final AuditService auditService;

    @org.springframework.beans.factory.annotation.Value("${app.rate-limit.trust-proxy-headers:false}")
    private boolean trustProxyHeaders = false;

    public AuditLogInterceptor(AuditService auditService) {
        this.auditService = auditService;
    }

    @Override
    public void afterCompletion(HttpServletRequest request, HttpServletResponse response, Object handler, Exception ex) {
        String method = request.getMethod();
        if (method == null || "OPTIONS".equalsIgnoreCase(method) || "HEAD".equalsIgnoreCase(method)) {
            return;
        }
        String uri = request.getRequestURI();
        if (uri == null || !uri.startsWith("/api/")) {
            return;
        }
        // Prevent recursive self-logging when viewing audit logs or posting relay client events (already logged directly)
        if ("GET".equalsIgnoreCase(method) && (uri.startsWith("/api/audit-logs") || uri.startsWith("/api/platform/audit-logs"))) {
            return;
        }
        if (uri.equals("/api/audit-logs/client-event")) {
            return;
        }

        String actorEmail = SecurityUtil.currentUsername();
        if ("anonymousUser".equals(actorEmail)) {
            actorEmail = null;
        }
        String actorRole = resolvePrimaryRole();
        boolean isPlatform = uri.startsWith("/api/platform") || RoleConstants.SUPER_ADMIN.equals(actorRole) || RoleUtil.hasRole(RoleConstants.SUPER_ADMIN);
        String scope = isPlatform ? AuditService.SCOPE_PLATFORM : AuditService.SCOPE_CLIENT;
        String sourceApp = resolveSourceApp(request, uri);
        Long storeId = resolveStoreId(request);
        String terminalId = request.getHeader("X-Terminal-Id");
        String ipAddress = resolveClientIp(request);
        int status = response.getStatus();

        String action = mapMethodToAction(method, uri);
        String[] entityParts = deriveEntityAndId(uri);
        String summary = method.toUpperCase(Locale.ROOT) + " " + uri + " -> " + status;

        auditService.recordHttpEventAsync(
                scope, sourceApp, actorEmail, actorRole, storeId, terminalId, ipAddress,
                method.toUpperCase(Locale.ROOT), uri, status,
                action, entityParts[0], entityParts[1], summary);
    }

    private static String resolvePrimaryRole() {
        Authentication auth = SecurityContextHolder.getContext().getAuthentication();
        if (auth == null || auth.getAuthorities() == null) return null;
        for (GrantedAuthority ga : auth.getAuthorities()) {
            String a = ga.getAuthority();
            if (a != null && a.startsWith("ROLE_")) {
                return a.substring(5);
            }
        }
        return null;
    }

    private static String resolveSourceApp(HttpServletRequest req, String uri) {
        String header = req.getHeader(CLIENT_APP_HEADER);
        if (header != null && !header.isBlank()) {
            return header.trim().toUpperCase(Locale.ROOT);
        }
        if (uri.startsWith("/api/public/qr")) {
            return "QR_MENU";
        }
        String xClient = req.getHeader("X-Client");
        if ("web".equalsIgnoreCase(xClient)) {
            return "ADMIN_WEB";
        }
        return "UNKNOWN";
    }

    private static Long resolveStoreId(HttpServletRequest req) {
        Object deviceStoreAttr = req.getAttribute(DeviceContextFilter.DEVICE_STORE_ATTRIBUTE);
        if (deviceStoreAttr instanceof Long trustedStoreId) {
            return trustedStoreId;
        }
        String h = req.getHeader("X-Store-Id");
        if (h == null || h.isBlank()) {
            h = req.getParameter("storeId");
        }
        if (h != null && !h.isBlank()) {
            try {
                return Long.parseLong(h.trim());
            } catch (NumberFormatException ignored) {
                return null;
            }
        }
        return null;
    }

    private String resolveClientIp(HttpServletRequest req) {
        if (trustProxyHeaders) {
            String xff = req.getHeader("X-Forwarded-For");
            if (xff != null && !xff.isBlank()) {
                int comma = xff.indexOf(',');
                return (comma > 0 ? xff.substring(0, comma) : xff).trim();
            }
        }
        return req.getRemoteAddr();
    }

    private static String mapMethodToAction(String method, String uri) {
        if (uri.endsWith("/login")) return "LOGIN";
        if (uri.endsWith("/unlock")) return "UNLOCK_USER";
        if (uri.endsWith("/credentials")) return "CHANGE_CREDENTIALS";
        if (uri.endsWith("/change-password")) return "CHANGE_PASSWORD";
        if (uri.endsWith("/change-username")) return "CHANGE_USERNAME";
        if (uri.endsWith("/refund")) return "REFUND";
        if (uri.endsWith("/void")) return "VOID";
        return switch (method.toUpperCase(Locale.ROOT)) {
            case "GET" -> "VIEW";
            case "POST" -> "CREATE";
            case "PUT" -> "UPDATE";
            case "PATCH" -> "PATCH";
            case "DELETE" -> "DELETE";
            default -> method.toUpperCase(Locale.ROOT);
        };
    }

    private static String[] deriveEntityAndId(String uri) {
        // Strip "/api/" and optional "/pos/" or "/platform/" or "/public/qr/"
        String path = uri.substring(5);
        for (String prefix : new String[]{"pos/", "platform/", "public/qr/"}) {
            if (path.startsWith(prefix)) {
                path = path.substring(prefix.length());
                break;
            }
        }
        String[] parts = path.split("/");
        String entity = parts.length > 0 && !parts[0].isBlank()
                ? parts[0].toUpperCase(Locale.ROOT).replace('-', '_')
                : "API";
        String entityId = null;
        for (int i = 1; i < parts.length; i++) {
            if (parts[i].matches("\\d+")) {
                entityId = parts[i];
                break;
            }
        }
        return new String[]{entity, entityId};
    }
}
