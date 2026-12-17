package com.kaknnea.pos.security;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.http.HttpMethod;
import org.springframework.security.authentication.AuthenticationManager;
import org.springframework.security.config.annotation.authentication.configuration.AuthenticationConfiguration;
import org.springframework.security.config.annotation.method.configuration.EnableMethodSecurity;
import org.springframework.security.config.annotation.web.builders.HttpSecurity;
import org.springframework.security.config.http.SessionCreationPolicy;
import org.springframework.security.crypto.bcrypt.BCryptPasswordEncoder;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.security.web.SecurityFilterChain;
import org.springframework.security.web.authentication.UsernamePasswordAuthenticationFilter;
import org.springframework.web.cors.CorsConfiguration;
import org.springframework.web.cors.CorsConfigurationSource;
import org.springframework.web.cors.UrlBasedCorsConfigurationSource;

import jakarta.servlet.FilterChain;
import jakarta.servlet.ServletException;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.web.filter.OncePerRequestFilter;

import java.io.IOException;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;

@Configuration
@EnableMethodSecurity
public class SecurityConfig {
    /** Files/paths produced by `flutter build web`, served from src/main/resources/static. */
    private static final String[] STATIC_WEB_APP_PATHS = {
            "/", "/index.html", "/main.dart.js", "/flutter.js", "/flutter_bootstrap.js",
            "/flutter_service_worker.js", "/manifest.json", "/version.json", "/favicon.png",
            "/assets/**", "/canvaskit/**", "/icons/**"
    };

    private final JwtAuthFilter jwtAuthFilter;

    @Value("${app.cors.allowed-origins:http://localhost:4200,http://localhost,http://localhost:3000,http://127.0.0.1:3000}")
    private String allowedOriginsRaw;

    /** Dev only: skip role checks — every authenticated request is permitted. */
    @Value("${app.security.permit-all:false}")
    private boolean devPermitAll;

    /** Dev only: disable JWT validation — no token required at all. */
    @Value("${app.dev.disable-auth:false}")
    private boolean devDisableAuth;

    public SecurityConfig(JwtAuthFilter jwtAuthFilter) {
        this.jwtAuthFilter = jwtAuthFilter;
    }

    @Bean
    public SecurityFilterChain securityFilterChain(HttpSecurity http) throws Exception {
        http.cors(cors -> cors.configurationSource(corsConfigurationSource()))
                .csrf(csrf -> csrf.disable())
                .sessionManagement(sm -> sm.sessionCreationPolicy(SessionCreationPolicy.STATELESS));

        if (devDisableAuth) {
            // DEV ONLY: no token required — permit every request and bypass @PreAuthorize
            http.authorizeHttpRequests(auth -> auth.anyRequest().permitAll());
            http.addFilterBefore(new OncePerRequestFilter() {
                @Override
                protected void doFilterInternal(HttpServletRequest req, HttpServletResponse res, FilterChain chain)
                        throws ServletException, IOException {
                    if (SecurityContextHolder.getContext().getAuthentication() == null) {
                        var auth = new UsernamePasswordAuthenticationToken(
                                "dev-user", null,
                                List.of(new SimpleGrantedAuthority("ROLE_OWNER"),
                                        new SimpleGrantedAuthority("PERM_PRODUCT_MANAGE"),
                                        new SimpleGrantedAuthority("PERM_POS_SALE")));
                        SecurityContextHolder.getContext().setAuthentication(auth);
                    }
                    chain.doFilter(req, res);
                }
            }, UsernamePasswordAuthenticationFilter.class);
        } else if (devPermitAll) {
            // DEV ONLY: token still required but role checks are skipped
            http.authorizeHttpRequests(auth -> auth
                    .requestMatchers("/auth/**", "/api/auth/**", "/swagger/**", "/api-docs/**",
                            "/actuator/health", "/media/**", "/api/settings/public/**", "/api/public/qr/**").permitAll()
                    .requestMatchers("/ws/**").permitAll()
                    .requestMatchers(HttpMethod.GET, STATIC_WEB_APP_PATHS).permitAll()
                    .anyRequest().authenticated());
            http.addFilterBefore(jwtAuthFilter, UsernamePasswordAuthenticationFilter.class);
        } else {
            // PRODUCTION: full role enforcement
            http.authorizeHttpRequests(auth -> auth
                    // Permit both /auth/... and /api/auth/... since frontend may call either path
                    .requestMatchers("/auth/**", "/api/auth/**", "/swagger/**", "/api-docs/**",
                            "/actuator/health", "/media/**", "/api/settings/public/**", "/api/public/qr/**", "/ws/**").permitAll()
                    // The Flutter web POS build is served as static files from this same jar
                    // (src/main/resources/static) — the browser must load index.html/JS/assets
                    // before the app can even show a login screen to obtain a JWT.
                    .requestMatchers(HttpMethod.GET, STATIC_WEB_APP_PATHS).permitAll()
                    .requestMatchers(HttpMethod.GET, "/api/products/**", "/api/categories/**")
                    .hasAnyRole("OWNER", "MANAGER", "CASHIER", "ACCOUNTANT", "ADMIN")
                    .anyRequest().authenticated());
            http.addFilterBefore(jwtAuthFilter, UsernamePasswordAuthenticationFilter.class);
        }

        return http.build();
    }

    @Bean
    public PasswordEncoder passwordEncoder() {
        return new BCryptPasswordEncoder();
    }

    @Bean
    public AuthenticationManager authenticationManager(AuthenticationConfiguration config) throws Exception {
        return config.getAuthenticationManager();
    }

    @Bean
    public CorsConfigurationSource corsConfigurationSource() {
        CorsConfiguration config = new CorsConfiguration();

        boolean wildcardCors = "*".equals(allowedOriginsRaw.trim());
        if (wildcardCors) {
            // Dev mode: allow every origin via pattern (required when credentials=true)
            config.setAllowedOriginPatterns(List.of("*"));
        } else {
            List<String> origins = Arrays.stream(allowedOriginsRaw.split(","))
                    .map(String::trim)
                    .filter(s -> !s.isEmpty())
                    .toList();
            config.setAllowedOrigins(origins);
            // Also allow origin patterns for any localhost port (helps with dev servers)
            // and for any device on the store's own private LAN/Wi-Fi (RFC 1918
            // ranges) — the QR ordering web app and companion apps are typically
            // served from a LAN IP whose exact host/port can't be known ahead of
            // time (see frontend-flutter-pos's lan_address.dart _isPrivateIPv4,
            // the same trust boundary this mirrors: devices on the store's own
            // network are already implicitly trusted elsewhere in this system).
            // This only affects which origins the browser is allowed to talk to —
            // every request still needs a valid JWT/permission check as before.
            List<String> patterns = new ArrayList<>(List.of(
                    "http://localhost:*",
                    "http://127.0.0.1:*",
                    "http://192.168.*.*:*",
                    "http://10.*.*.*:*"));
            for (int secondOctet = 16; secondOctet <= 31; secondOctet++) {
                patterns.add("http://172." + secondOctet + ".*.*:*");
            }
            config.setAllowedOriginPatterns(patterns);
        }

        config.setAllowedMethods(List.of("GET", "POST", "PUT", "DELETE", "OPTIONS", "PATCH"));
        config.setAllowedHeaders(List.of("*"));
        config.setAllowCredentials(true);
        config.setExposedHeaders(List.of("Authorization"));
        UrlBasedCorsConfigurationSource source = new UrlBasedCorsConfigurationSource();
        source.registerCorsConfiguration("/**", config);
        return source;
    }
}
