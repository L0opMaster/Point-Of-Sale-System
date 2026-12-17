package com.kaknnea.pos.security;

import jakarta.servlet.FilterChain;
import jakarta.servlet.ServletException;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import org.springframework.stereotype.Component;
import org.springframework.web.filter.OncePerRequestFilter;

import java.io.IOException;

/**
 * Defense-in-depth headers on uploaded media served from {@code /media/**}: prevents browsers
 * from MIME-sniffing or executing active content on the POS/Admin origin.
 */
@Component
public class MediaSecurityHeaderFilter extends OncePerRequestFilter {

    @Override
    protected void doFilterInternal(HttpServletRequest request, HttpServletResponse response, FilterChain filterChain)
            throws ServletException, IOException {
        String uri = request.getRequestURI();
        String context = request.getContextPath();
        if (uri != null) {
            String path = (context != null && !context.isEmpty() && uri.startsWith(context))
                    ? uri.substring(context.length())
                    : uri;
            if (path.startsWith("/media/")) {
                response.setHeader("X-Content-Type-Options", "nosniff");
                response.setHeader("Content-Security-Policy", "default-src 'none'; sandbox");
            }
        }
        filterChain.doFilter(request, response);
    }
}
