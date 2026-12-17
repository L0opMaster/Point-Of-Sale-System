package com.kaknnea.pos.security;

import jakarta.servlet.FilterChain;
import jakarta.servlet.ServletException;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import java.io.IOException;
import java.util.LinkedHashSet;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.Authentication;
import org.springframework.security.core.GrantedAuthority;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.stereotype.Component;
import org.springframework.web.filter.OncePerRequestFilter;

/**
 * The OWNER role holds every permission except the infrastructure ones ({@link InfrastructurePermissions}). Done once, here, on the
 * authenticated request, so every {@code hasAuthority} check and every service-level permission test sees it, however the authentication
 * was produced (token, dev switch, test). The OWNER role cannot be edited, so this bypass cannot be narrowed or widened from the Roles
 * screen. An infrastructure permission granted to the owner personally arrives with the authentication and stays.
 */
@Component
public class OwnerAuthorityFilter extends OncePerRequestFilter {

    private final AuthorityService authorityService;

    public OwnerAuthorityFilter(AuthorityService authorityService) {
        this.authorityService = authorityService;
    }

    @Override
    protected void doFilterInternal(HttpServletRequest request, HttpServletResponse response, FilterChain chain)
            throws ServletException, IOException {
        Authentication auth = SecurityContextHolder.getContext().getAuthentication();
        if (auth != null && auth.isAuthenticated()
                && auth.getAuthorities().stream().anyMatch(a -> "ROLE_OWNER".equals(a.getAuthority()))) {
            var expanded = new LinkedHashSet<GrantedAuthority>(auth.getAuthorities());
            authorityService.ownerPermissionNames().forEach(p -> expanded.add(AuthorityService.permission(p)));
            var widened = new UsernamePasswordAuthenticationToken(auth.getPrincipal(), auth.getCredentials(), expanded);
            widened.setDetails(auth.getDetails());
            SecurityContextHolder.getContext().setAuthentication(widened);
        }
        chain.doFilter(request, response);
    }
}
