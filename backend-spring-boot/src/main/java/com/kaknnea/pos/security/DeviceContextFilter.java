package com.kaknnea.pos.security;

import com.kaknnea.pos.domain.Device;
import com.kaknnea.pos.repository.DeviceRepository;
import jakarta.servlet.FilterChain;
import jakarta.servlet.ServletException;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import org.springframework.stereotype.Component;
import org.springframework.web.filter.OncePerRequestFilter;

import java.io.IOException;

/**
 * Works out which device a request comes from and which register that device is bound to, and records the
 * answer as request attributes for {@code ShiftResolver}. It rejects a request only from a TERMINATED device (a manager revoked it,
 * see {@code DeviceService#terminate}): 401 {@code DEVICE_TERMINATED}, so the app drops its session. Signing in is left to
 * {@code AuthService}, which answers with a message the sign-in screen can show.
 *
 * <p>Terminal identity, strongest first:
 * <ol>
 *   <li>the {@code tid} claim signed into the JWT at login (set by {@link JwtAuthFilter});</li>
 *   <li>the {@value #TERMINAL_HEADER} header - a transition fallback for sessions without the claim.</li>
 * </ol>
 * When the claim exists the header is ignored. Neither is cryptographic device attestation: the terminal id is
 * whatever the client declared at login, so binding is a consistency/safety control (it removes ambiguity and
 * stops a cashier steering money to an arbitrary register), not a defence against a deliberately forged id.
 * Only an ACTIVE device produces a binding: through the register it holds, or - when it holds none - through the store assigned to it.
 * Anything else is a legacy, unbound request.
 */
@Component
public class DeviceContextFilter extends OncePerRequestFilter {

    public static final String TERMINAL_HEADER = "X-Terminal-Id";
    public static final String TERMINATED_CODE = "DEVICE_TERMINATED";
    /** 403 code: the request came from a device no administrator has placed anywhere yet (no register, no store). */
    public static final String UNASSIGNED_CODE = "DEVICE_UNASSIGNED";
    public static final String TERMINAL_ATTRIBUTE = "kaknnea.terminalId";
    public static final String BOUND_REGISTER_ATTRIBUTE = "kaknnea.boundRegisterId";
    /** The store assigned to an active device that holds NO register (a waiter phone, a kitchen screen); see {@code DeviceService#assignStore}. */
    public static final String DEVICE_STORE_ATTRIBUTE = "kaknnea.deviceStoreId";
    public static final String DEVICE_ATTRIBUTE = "kaknnea.deviceId";

    private final DeviceRepository deviceRepository;

    @org.springframework.beans.factory.annotation.Value("${app.security.require-device-placement:false}")
    private boolean requireDevicePlacement = false;

    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private com.kaknnea.pos.service.PlatformSecurityPolicyService securityPolicyService;

    public DeviceContextFilter(DeviceRepository deviceRepository) {
        this.deviceRepository = deviceRepository;
    }

    @Override
    protected void doFilterInternal(HttpServletRequest request, HttpServletResponse response, FilterChain chain)
            throws ServletException, IOException {
        String terminalId = (String) request.getAttribute(TERMINAL_ATTRIBUTE);
        if (terminalId == null || terminalId.isBlank()) {
            terminalId = request.getHeader(TERMINAL_HEADER);
        }
        if (terminalId != null && !terminalId.isBlank()) {
            terminalId = terminalId.trim();
            request.setAttribute(TERMINAL_ATTRIBUTE, terminalId);
            Device device = deviceRepository.findByTerminalId(terminalId).orElse(null);
            if (device != null && !device.isActive() && !isSignIn(request)) {
                response.setStatus(HttpServletResponse.SC_UNAUTHORIZED);
                response.setContentType("application/json");
                response.getWriter().write("{\"message\":\"This device has been terminated.\",\"code\":\"" + TERMINATED_CODE + "\"}");
                return;
            }
            boolean placed = false;
            if (device != null && device.isActive()) {
                request.setAttribute(DEVICE_ATTRIBUTE, device.getId());
                if (device.getRegister() != null) {
                    request.setAttribute(BOUND_REGISTER_ATTRIBUTE, device.getRegister().getId());
                    if (device.getRegister().getStore() != null) {
                        request.setAttribute(DEVICE_STORE_ATTRIBUTE, device.getRegister().getStore().getId());
                    }
                    placed = true;
                } else if (device.getStore() != null) {
                    // no register, but top management put it in a store: that store is its physical context, like a register's store
                    request.setAttribute(DEVICE_STORE_ATTRIBUTE, device.getStore().getId());
                    placed = true;
                }
            }
            // Optional strict placement mode (toggleable live by SUPER_ADMIN via /api/platform/security-policy):
            // when false, active unplaced devices are auto-allowed and fall back to the signed-in user's own store membership,
            // while TERMINATED devices are still immediately rejected above with 401 DEVICE_TERMINATED.
            boolean strictPlacement = securityPolicyService != null
                    ? securityPolicyService.isRequireDevicePlacement()
                    : requireDevicePlacement;
            if (strictPlacement && !placed && !isSignIn(request) && !mayRunUnplaced(request)) {
                response.setStatus(HttpServletResponse.SC_FORBIDDEN);
                response.setContentType("application/json");
                response.getWriter().write("{\"message\":\"This device has not been assigned to a branch yet.\",\"code\":\"" + UNASSIGNED_CODE + "\"}");
                return;
            }
        }
        chain.doFilter(request, response);
    }

    /**
     * What an unplaced device may still do:
     * <ul>
     *   <li>ask who it is and whether it is placed: {@code /api/auth/me}, {@code /api/auth/logout}, {@code /api/devices/current};</li>
     *   <li>be set up: an administrator on a brand-new POS binds THIS device to a register from it ({@code /api/devices/**}, and the store /
     *       register lists that screen reads). Each of those endpoints still checks its own permission and the target store;</li>
     *   <li>anything, for Top Management (SYSTEM_GLOBAL_ACCESS): their device never fixes their store (they switch stores), so an owner's
     *       phone or an unbound owner terminal is not "unassigned".</li>
     * </ul>
     */
    private static boolean mayRunUnplaced(HttpServletRequest request) {
        String path = request.getRequestURI() == null ? "" : request.getRequestURI();
        String context = request.getContextPath() == null ? "" : request.getContextPath();
        if (!context.isEmpty() && path.startsWith(context)) {
            path = path.substring(context.length());
        }
        if (path.equals("/api/auth/me") || path.equals("/api/auth/logout") || path.startsWith("/api/devices/") || path.equals("/api/devices")) {
            return true;
        }
        boolean read = "GET".equalsIgnoreCase(request.getMethod());
        if (read && (path.equals("/api/registers") || path.equals("/api/stores") || path.equals("/api/users/me/stores"))) {
            return true;
        }
        if (com.kaknnea.pos.util.RoleUtil.hasAuthority(AuthConstants.PERM_SYSTEM_GLOBAL_ACCESS)) {
            return true;
        }
        // Back Office General Staff (V210) may use Back Office APIs (including read-only shift/receipt reports)
        // on an unbound device, while till operations (mutations & active register shift) still require a bound register.
        if (com.kaknnea.pos.util.RoleUtil.hasAuthority(AuthConstants.PERM_BACKOFFICE_ACCESS)
                && !isTillOperation(path, read)) {
            return true;
        }
        return false;
    }

    private static boolean isTillOperation(String path, boolean isGet) {
        if (path.startsWith("/api/carts/") || path.equals("/api/carts")) {
            return true;
        }
        if (path.equals("/api/shifts/current") || path.equals("/api/shifts/active")) {
            return true;
        }
        if (!isGet && (path.startsWith("/api/pos/") || path.equals("/api/pos")
                || path.startsWith("/api/sales/") || path.equals("/api/sales")
                || path.startsWith("/api/payments/") || path.equals("/api/payments")
                || path.startsWith("/api/shifts/") || path.equals("/api/shifts"))) {
            return true;
        }
        return false;
    }

    private static boolean isSignIn(HttpServletRequest request) {
        String uri = request.getRequestURI();
        if (uri == null) {
            return false;
        }
        return uri.endsWith("/api/auth/login")
                || uri.endsWith("/auth/login")
                || uri.endsWith("/api/auth/device-enrollment");
    }
}
