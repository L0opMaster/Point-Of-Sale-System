package com.kaknnea.pos.controller;

import java.util.Map;
import java.util.Set;
import java.util.regex.Pattern;
import org.springframework.context.ApplicationContextInitializer;
import org.springframework.context.ConfigurableApplicationContext;
import org.springframework.core.env.Environment;

/**
 * Endpoint guard for the DB-backed supplier-invoice integration tests that use {@code application-test.properties}.
 *
 * <p>Those tests run Flyway migrations against whatever {@code spring.datasource.url}
 * resolves to, so they must never be pointed at a server that is not a disposable test server. This guard is deliberately
 * strict and has NO defaults:
 * <ul>
 *   <li>{@code TEST_DB_HOST} must be exactly {@code 127.0.0.1} and {@code TEST_DB_PORT} must be set, numeric, within
 *       1024-65535 and not 3306 (the usual development MySQL) or 3310 (the old shared test port);</li>
 *   <li>{@code TEST_DB_USER} and {@code TEST_DB_PASSWORD} must be set, so no built-in credential is used silently, and the pair
 *       must not be the placeholder pair that application-test.properties falls back to (rejecting only that exact pair; no
 *       general password-strength policy);</li>
 *   <li>the datasource URL that Spring actually resolved must be exactly that endpoint and the database
 *       {@value #DATABASE}, and Flyway must have no settings of its own: no {@code spring.flyway.url}, {@code user} or
 *       {@code password} (so Flyway always uses the validated datasource and credentials).</li>
 * </ul>
 *
 * <p>It runs twice, both before any database is touched: {@link #verifyEnvironment()} from a static {@code @BeforeAll} (before
 * Spring creates the test instance, which is when the context is loaded), and {@link Guard} as a context initializer (after
 * the environment is built, before any bean, datasource or Flyway exists). No value of a password is ever put in a message.
 */
public final class DisposableTestEndpoint {

    static final String DATABASE = "kaknnea_pos_test";
    private static final String LOOPBACK_HOST = "127.0.0.1";
    private static final Set<Integer> FORBIDDEN_PORTS = Set.of(3306, 3310);
    /** The credential pair application-test.properties falls back to when TEST_DB_USER / TEST_DB_PASSWORD are unset. */
    private static final String PLACEHOLDER_USER = "kaknnea";
    private static final String PLACEHOLDER_PASSWORD = "kaknnea";

    private DisposableTestEndpoint() {
    }

    /** "127.0.0.1:port" from the two variables; throws unless both are present and acceptable. */
    static String endpoint(String host, String port) {
        if (!LOOPBACK_HOST.equals(host)) {
            throw refuse("TEST_DB_HOST must be set to exactly " + LOOPBACK_HOST);
        }
        if (port == null) {
            throw refuse("TEST_DB_PORT must be set explicitly");
        }
        int number;
        try {
            number = Integer.parseInt(port);
        } catch (NumberFormatException e) {
            throw refuse("TEST_DB_PORT is not a number");
        }
        if (!Integer.toString(number).equals(port)) {
            throw refuse("TEST_DB_PORT must be written as a plain number");
        }
        if (number < 1024 || number > 65535) {
            throw refuse("TEST_DB_PORT " + number + " is outside 1024-65535");
        }
        if (FORBIDDEN_PORTS.contains(number)) {
            throw refuse("TEST_DB_PORT " + number + " is not a disposable-server port");
        }
        return LOOPBACK_HOST + ":" + number;
    }

    /** Environment-only check: endpoint and explicit credentials. Returns the validated endpoint. */
    static String verifyEnvironment(Map<String, String> env) {
        String endpoint = endpoint(env.get("TEST_DB_HOST"), env.get("TEST_DB_PORT"));
        requireText(env.get("TEST_DB_USER"), "TEST_DB_USER");
        requireText(env.get("TEST_DB_PASSWORD"), "TEST_DB_PASSWORD");
        if (PLACEHOLDER_USER.equals(env.get("TEST_DB_USER")) && PLACEHOLDER_PASSWORD.equals(env.get("TEST_DB_PASSWORD"))) {
            throw refuse("TEST_DB_USER / TEST_DB_PASSWORD are the built-in placeholder pair of application-test.properties; "
                    + "supply dedicated disposable-test credentials");
        }
        return endpoint;
    }

    static String verifyEnvironment() {
        return verifyEnvironment(System.getenv());
    }

    /**
     * The values Spring resolved for the datasource: the URL must be exactly the validated endpoint and database (no other
     * host, no extra hosts, no failover or replication form), the user and password must be the explicit TEST_DB_ ones, and
     * Flyway must have no settings of its own. Flyway then uses the datasource and its credentials: Spring Boot lets
     * {@code spring.flyway.user} / {@code spring.flyway.password} replace the datasource credentials even when the URL is the
     * same, and {@code spring.flyway.url} replaces the URL, so any of the three (even blank) is refused. Each is passed as
     * resolved by the Spring {@link Environment} (null when absent); only the property NAME is ever put in a message.
     */
    static void verifyResolved(Map<String, String> env, String url, String user, String password, String flywayUrl,
            String flywayUser, String flywayPassword) {
        String endpoint = verifyEnvironment(env);
        if (url == null || !Pattern.matches("jdbc:mysql://" + Pattern.quote(endpoint) + "/" + DATABASE + "(\\?[^,]*)?", url)) {
            throw refuse("the resolved datasource URL is not the validated disposable endpoint and database " + DATABASE);
        }
        if (!env.get("TEST_DB_USER").equals(user) || !env.get("TEST_DB_PASSWORD").equals(password)) {
            throw refuse("the resolved datasource credentials are not the explicit TEST_DB_USER / TEST_DB_PASSWORD");
        }
        if (flywayUrl != null) {
            throw refuse("a separate spring.flyway.url is configured");
        }
        if (flywayUser != null) {
            throw refuse("a separate spring.flyway.user is configured");
        }
        if (flywayPassword != null) {
            throw refuse("a separate spring.flyway.password is configured");
        }
    }

    /**
     * The same check against the final Spring {@link Environment}, which already resolves every property source (properties
     * files, {@code @TestPropertySource}, system properties, OS environment variables in their relaxed {@code SPRING_FLYWAY_USER}
     * form, dynamic properties applied earlier). Both guards call this single entry point.
     */
    static void verifyResolved(Map<String, String> env, Environment environment) {
        verifyResolved(env, environment.getProperty("spring.datasource.url"), environment.getProperty("spring.datasource.username"),
                environment.getProperty("spring.datasource.password"), environment.getProperty("spring.flyway.url"),
                environment.getProperty("spring.flyway.user"), environment.getProperty("spring.flyway.password"));
    }

    private static void requireText(String value, String name) {
        if (value == null || value.isBlank() || !value.equals(value.trim())) {
            throw refuse(name + " must be set explicitly (no blank or padded value)");
        }
    }

    private static IllegalStateException refuse(String reason) {
        return new IllegalStateException("refusing to run a DB-backed test: " + reason);
    }

    /**
     * Context initializer: runs after the Spring environment is built (test property sources included) and before any bean,
     * the datasource or Flyway is created, so a wrong target stops the context from starting at all.
     */
    public static class Guard implements ApplicationContextInitializer<ConfigurableApplicationContext> {
        @Override
        public void initialize(ConfigurableApplicationContext context) {
            verifyResolved(System.getenv(), context.getEnvironment());
        }
    }
}
