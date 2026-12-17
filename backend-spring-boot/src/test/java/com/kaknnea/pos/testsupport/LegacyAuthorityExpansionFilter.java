package com.kaknnea.pos.testsupport;

import jakarta.servlet.FilterChain;
import jakarta.servlet.ServletException;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import java.io.IOException;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.Authentication;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.stereotype.Component;
import org.springframework.web.filter.OncePerRequestFilter;

/**
 * TEST CLASSPATH ONLY. Gives every authenticated test request the granular permissions a migrated database would give the legacy permissions it
 * carries (see {@link LegacyAuthorityExpansion}). Runs after the security filter chain, like the production OwnerAuthorityFilter does inside it,
 * and before the method-security checks of the controllers.
 */
@Component
public class LegacyAuthorityExpansionFilter extends OncePerRequestFilter {

    @Override
    protected void doFilterInternal(HttpServletRequest request, HttpServletResponse response, FilterChain chain) throws ServletException, IOException {
        Authentication auth = SecurityContextHolder.getContext().getAuthentication();
        if (auth != null && auth.isAuthenticated()) {
            var expanded = LegacyAuthorityExpansion.expand(auth.getAuthorities());
            if (expanded.size() != auth.getAuthorities().size()) {
                var widened = new UsernamePasswordAuthenticationToken(auth.getPrincipal(), auth.getCredentials(), expanded);
                widened.setDetails(auth.getDetails());
                SecurityContextHolder.getContext().setAuthentication(widened);
            }
        }
        chain.doFilter(request, response);
    }
}
