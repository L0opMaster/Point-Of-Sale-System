package com.kaknnea.pos.security;

import java.util.Arrays;
import java.util.List;
import java.util.Locale;
import java.util.Set;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.core.env.Environment;
import org.springframework.stereotype.Component;

/**
 * The two dev switches that remove authorization ({@code app.dev.disable-auth}: no token needed, everybody is OWNER;
 * {@code app.security.permit-all}: every signed-in user holds every permission) may be on ONLY when the active profile is
 * {@code local} or {@code dev} AND the datasource host is loopback. Anything else stops the application at startup.
 * The messages name the settings and never the datasource URL (it can carry credentials).
 */
public final class AuthBypassLock {
    static final Set<String> BYPASS_PROFILES = Set.of("local", "dev");
    private static final Pattern HOST = Pattern.compile("^jdbc:[a-z0-9]+://(?:[^/@]*@)?(\\[[^\\]]+\\]|[^/:?]+)");

    private AuthBypassLock() {}

    public static void verify(boolean disableAuth, boolean permitAll, String[] activeProfiles, String datasourceUrl) {
        if (!disableAuth && !permitAll) {
            return;
        }
        String which = disableAuth && permitAll ? "app.dev.disable-auth and app.security.permit-all are"
                : disableAuth ? "app.dev.disable-auth is" : "app.security.permit-all is";
        List<String> profiles = Arrays.stream(activeProfiles == null ? new String[0] : activeProfiles)
                .map(p -> p.toLowerCase(Locale.ROOT)).toList();
        if (profiles.stream().noneMatch(BYPASS_PROFILES::contains)) {
            throw new IllegalStateException("Refusing to start: " + which + " enabled, but the active profile is not 'local' or 'dev'. "
                    + "These switches remove authorization and may only be used locally. Turn them off.");
        }
        if (!isLoopback(datasourceUrl)) {
            throw new IllegalStateException("Refusing to start: " + which + " enabled, but the database host is not loopback "
                    + "(localhost, 127.0.0.1 or ::1). These switches remove authorization and may only be used against a local database.");
        }
    }

    static boolean isLoopback(String url) {
        if (url == null) {
            return false;
        }
        Matcher m = HOST.matcher(url.trim().toLowerCase(Locale.ROOT));
        if (!m.find()) {
            return false;
        }
        String host = m.group(1);
        return host.equals("localhost") || host.equals("127.0.0.1") || host.equals("[::1]") || host.equals("::1");
    }

    public static void verifyProdCredentials(String[] activeProfiles, String datasourcePassword) {
        List<String> profiles = Arrays.stream(activeProfiles == null ? new String[0] : activeProfiles)
                .map(p -> p.toLowerCase(Locale.ROOT)).toList();
        if (!profiles.contains("prod")) {
            return;
        }
        String pw = datasourcePassword == null ? "" : datasourcePassword.trim();
        if (pw.isEmpty() || "mypassword".equals(pw)) {
            throw new IllegalStateException(
                    "Refusing to start in 'prod' profile with blank or default DB_PASSWORD. Set a strong DB_PASSWORD environment variable.");
        }
    }

    /** Runs the check once the environment is known, before any request is served. */
    @Component
    static class Startup {
        Startup(Environment env,
                @Value("${app.dev.disable-auth:false}") boolean disableAuth,
                @Value("${app.security.permit-all:false}") boolean permitAll,
                @Value("${spring.datasource.url:}") String url,
                @Value("${spring.datasource.password:}") String dbPassword) {
            verify(disableAuth, permitAll, env.getActiveProfiles(), url);
            verifyProdCredentials(env.getActiveProfiles(), dbPassword);
        }
    }
}
