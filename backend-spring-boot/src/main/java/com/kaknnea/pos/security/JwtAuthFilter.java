package com.kaknnea.pos.security;

import com.kaknnea.pos.domain.Permission;
import com.kaknnea.pos.repository.PermissionRepository;
import jakarta.servlet.FilterChain;
import jakarta.servlet.ServletException;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpHeaders;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.security.web.authentication.WebAuthenticationDetailsSource;
import org.springframework.stereotype.Component;
import org.springframework.web.filter.OncePerRequestFilter;

import java.io.IOException;
import java.util.LinkedHashSet;
import java.util.stream.Collectors;

@Component
public class JwtAuthFilter extends OncePerRequestFilter {
    private static final Logger log = LoggerFactory.getLogger(JwtAuthFilter.class);

    private final JwtUtil jwtUtil;
    private final PermissionRepository permissionRepository;
    private final AuthorityService authorityService;

    /** Dev only: when true every authenticated user receives all permissions,
     *  bypassing @PreAuthorize method-level checks as well as URL-level role checks. */
    @Value("${app.security.permit-all:false}")
    private boolean devPermitAll;

    public JwtAuthFilter(JwtUtil jwtUtil, PermissionRepository permissionRepository, AuthorityService authorityService) {
        this.jwtUtil = jwtUtil;
        this.permissionRepository = permissionRepository;
        this.authorityService = authorityService;
    }

    /** Sign-in and reset calls never need a session; a stale token sent along with them must not block them. */
    private static boolean isPublicAuthCall(HttpServletRequest request) {
        String p = request.getRequestURI();
        return p.equals("/api/auth/login") || p.equals("/auth/login") || p.equals("/api/auth/request-reset")
                || p.equals("/auth/request-reset") || p.equals("/api/auth/reset") || p.equals("/auth/reset");
    }

    private static void rejectSession(HttpServletResponse response) throws IOException {
        response.setStatus(HttpServletResponse.SC_UNAUTHORIZED);
        response.setContentType("application/json");
        response.getWriter().write("{\"message\":\"Your session is no longer valid. Please sign in again.\",\"code\":\"SESSION_REVOKED\"}");
    }

    @Override
    protected void doFilterInternal(HttpServletRequest request, HttpServletResponse response, FilterChain filterChain)
            throws ServletException, IOException {
        String header = request.getHeader(HttpHeaders.AUTHORIZATION);
        if (header != null && header.startsWith("Bearer ")) {
            String token = header.substring(7);
            boolean revoked = false;
            try {
                JwtUtil.JwtUser jwtUser = jwtUtil.parse(token);
                // Still allowed in? Read on EVERY request: a disabled user, or a changed/reset password (token_version),
                // ends the session on the next call. A token issued before token_version existed carries no version = 0.
                var state = authorityService.authState(jwtUser.email());
                if (state.isEmpty() || !state.get().active() || state.get().tokenVersion() != jwtUser.tokenVersion()) {
                    revoked = true;
                } else {
                    authenticate(request, jwtUser);
                }
            } catch (Exception ex) {
                log.warn("Failed JWT validation for request {} {}: {}",
                        request.getMethod(), request.getRequestURI(), ex.getMessage());
                SecurityContextHolder.clearContext();
            }
            if (revoked) {
                SecurityContextHolder.clearContext();
                // a sign-in/reset call with a stale token simply proceeds unauthenticated; anything else is refused
                if (!isPublicAuthCall(request)) {
                    rejectSession(response);
                    return;
                }
            }
        }
        filterChain.doFilter(request, response);
    }

    private void authenticate(HttpServletRequest request, JwtUtil.JwtUser jwtUser) {
        // Roles and permissions come from the database (cached about 60 s), not from the token, so a role edit
        // reaches the user without a new login. The token's own claims are only what old apps read at login.
        var snapshot = authorityService.snapshot(jwtUser.email());
        var authorities = new LinkedHashSet<org.springframework.security.core.GrantedAuthority>();
        snapshot.roles().forEach(r -> authorities.add(AuthorityService.role(r)));
        snapshot.permissions().forEach(p -> authorities.add(AuthorityService.permission(p)));
        // DEV-ONLY: when `app.security.permit-all=true`, grant every permission to every authenticated user so
        // @PreAuthorize method-level checks are also bypassed in dev. Refused at startup outside local/dev + loopback
        // database (AuthBypassLock).
        if (devPermitAll) {
            authorities.addAll(permissionRepository.findAll().stream()
                    .map(Permission::getName)
                    .map(AuthorityService::permission)
                    .collect(Collectors.toSet()));
        }
        if (log.isDebugEnabled()) {
            log.debug("JWT auth success for user {} on {} with roles={} perms={}",
                    jwtUser.email(), request.getMethod() + " " + request.getRequestURI(),
                    snapshot.roles(), snapshot.permissions());
        }
        if (jwtUser.terminalId() != null) {
            // The device this session was logged in from (signed into the token at login).
            request.setAttribute(DeviceContextFilter.TERMINAL_ATTRIBUTE, jwtUser.terminalId());
        }
        var auth = new UsernamePasswordAuthenticationToken(jwtUser.email(), null, authorities);
        auth.setDetails(new WebAuthenticationDetailsSource().buildDetails(request));
        SecurityContextHolder.getContext().setAuthentication(auth);
    }
}
