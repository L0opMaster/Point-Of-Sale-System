package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertDoesNotThrow;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertSame;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.Mockito.doReturn;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

import java.io.IOException;
import java.net.URISyntaxException;
import java.io.InputStream;
import java.net.URL;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Properties;
import java.util.Set;
import org.junit.jupiter.api.Test;
import org.springframework.core.env.MapPropertySource;
import org.springframework.core.env.StandardEnvironment;
import org.springframework.core.env.SystemEnvironmentPropertySource;
import org.springframework.context.ConfigurableApplicationContext;
import org.springframework.core.io.support.SpringFactoriesLoader;
import org.springframework.mock.env.MockEnvironment;
import org.springframework.test.context.ContextCustomizer;
import org.springframework.test.context.ContextCustomizerFactory;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.springframework.test.context.MergedContextConfiguration;

/**
 * No database, no Spring context, no Flyway: the decision logic of {@link DisposableTestContextGuard} (registered in Batch 1). The Spring objects used here are plain value objects, a {@link MockEnvironment} and Mockito mocks.
 */
class DisposableTestContextGuardTest {

    private static final String PROFILE = "classpath:application-test.properties";
    private static final String URL = "jdbc:mysql://127.0.0.1:33950/kaknnea_pos_test?useSSL=false&createDatabaseIfNotExist=true";
    private static final ContextCustomizer SELF = DisposableTestContextGuard.Customizer.INSTANCE;

    /** Stands in for spring-test's package-private DynamicPropertiesContextCustomizer: the guard recognises it by class name. */
    static final class DynamicPropertiesContextCustomizer implements ContextCustomizer {
        @Override
        public void customizeContext(ConfigurableApplicationContext context, MergedContextConfiguration mergedConfig) {
        }
    }

    static final class TestClassWithDynamicProperties {
        @DynamicPropertySource
        static void properties(DynamicPropertyRegistry registry) {
        }
    }

    private static Map<String, String> goodEnv() {
        return Map.of("TEST_DB_HOST", "127.0.0.1", "TEST_DB_PORT", "33950", "TEST_DB_USER", "tester", "TEST_DB_PASSWORD", "s3cret");
    }

    private static MockEnvironment goodEnvironment() {
        return new MockEnvironment().withProperty("spring.datasource.url", URL).withProperty("spring.datasource.username", "tester")
                .withProperty("spring.datasource.password", "s3cret");
    }

    private static void validate(String[] locations, List<ContextCustomizer> customizers, MockEnvironment environment, Map<String, String> env) {
        DisposableTestContextGuard.validate(DisposableTestContextGuardTest.class, locations, customizers, SELF, environment, env);
    }

    private static void validate(Class<?> testClass, String[] locations, List<ContextCustomizer> customizers, MockEnvironment environment,
            Map<String, String> env) {
        DisposableTestContextGuard.validate(testClass, locations, customizers, SELF, environment, env);
    }

    // ── which contexts are subject to the guard ──────────────────────────

    @Test
    void theTestProfileFile_isRecognisedInEveryPlausibleLocationForm() {
        for (String location : new String[] {"classpath:application-test.properties", "classpath:/application-test.properties",
                "application-test.properties", "file:/tmp/application-test.properties", "classpath:config/application-test.properties"}) {
            assertTrue(DisposableTestContextGuard.usesTestProfile(new String[] {location}), location);
        }
        assertTrue(DisposableTestContextGuard.usesTestProfile(new String[] {"classpath:other.properties", PROFILE}));
    }

    @Test
    void otherLocations_areNotTheTestProfile() {
        for (String location : new String[] {"classpath:application.properties", "classpath:application-test.properties.bak",
                "classpath:my-application-test.properties", "classpath:application-test.yml", ""}) {
            assertFalse(DisposableTestContextGuard.usesTestProfile(new String[] {location}), location);
        }
        assertFalse(DisposableTestContextGuard.usesTestProfile(new String[0]));
        assertFalse(DisposableTestContextGuard.usesTestProfile(null));
        assertFalse(DisposableTestContextGuard.usesTestProfile(new String[] {null}));
    }

    @Test
    void aContextThatDoesNotLoadTheTestProfile_isLeftAlone_whateverItsEnvironmentLooksLike() {
        // the Testcontainers test: dynamic datasource, a container URL on a random port, no application-test.properties
        MockEnvironment container = new MockEnvironment().withProperty("spring.datasource.url", "jdbc:mysql://localhost:55123/test")
                .withProperty("spring.datasource.username", "test").withProperty("spring.datasource.password", "test");
        assertDoesNotThrow(() -> validate(new String[0], List.of(SELF), container, Map.of()));
        assertDoesNotThrow(() -> validate(new String[] {"classpath:other.properties"}, List.of(SELF), container, Map.of()));
        // even a 3306 URL is not this guard's business when the profile file is not loaded
        assertDoesNotThrow(() -> validate(null, List.of(SELF), new MockEnvironment().withProperty("spring.datasource.url", "jdbc:mysql://127.0.0.1:3306/x"), Map.of()));
    }

    // ── what is refused when the profile is loaded ───────────────────────

    @Test
    void anAllowedDisposableEndpoint_isAccepted() {
        assertDoesNotThrow(() -> validate(new String[] {PROFILE}, List.of(SELF), goodEnvironment(), goodEnv()));
    }

    @Test
    void port3310_andPort3306_areRejected_whetherInTheEnvironmentOrOnlyInTheResolvedUrl() {
        for (String port : new String[] {"3310", "3306"}) {
            Map<String, String> env = Map.of("TEST_DB_HOST", "127.0.0.1", "TEST_DB_PORT", port, "TEST_DB_USER", "tester", "TEST_DB_PASSWORD", "s3cret");
            MockEnvironment sameUrl = new MockEnvironment().withProperty("spring.datasource.url", "jdbc:mysql://127.0.0.1:" + port + "/kaknnea_pos_test")
                    .withProperty("spring.datasource.username", "tester").withProperty("spring.datasource.password", "s3cret");
            assertThrows(IllegalStateException.class, () -> validate(new String[] {PROFILE}, List.of(SELF), sameUrl, env), port);
        }
        // a valid TEST_DB_PORT but a URL that resolved to the old default port: mismatch
        MockEnvironment oldDefault = new MockEnvironment().withProperty("spring.datasource.url", "jdbc:mysql://127.0.0.1:3310/kaknnea_pos_test")
                .withProperty("spring.datasource.username", "tester").withProperty("spring.datasource.password", "s3cret");
        assertThrows(IllegalStateException.class, () -> validate(new String[] {PROFILE}, List.of(SELF), oldDefault, goodEnv()));
    }

    @Test
    void unsetVariables_meaningTheFallbackDefaultsOfThePropertiesFile_areRejected() {
        MockEnvironment defaults = new MockEnvironment().withProperty("spring.datasource.url", "jdbc:mysql://127.0.0.1:3310/kaknnea_pos_test")
                .withProperty("spring.datasource.username", "kaknnea").withProperty("spring.datasource.password", "kaknnea");
        assertThrows(IllegalStateException.class, () -> validate(new String[] {PROFILE}, List.of(SELF), defaults, Map.of()));
    }

    @Test
    void nonLoopbackHosts_blankOrMalformedValues_defaultCredentialsAndAFlywayUrl_areRejected() {
        for (String host : new String[] {"localhost", "db.example.com", "10.0.0.5", ""}) {
            Map<String, String> env = Map.of("TEST_DB_HOST", host, "TEST_DB_PORT", "33950", "TEST_DB_USER", "tester", "TEST_DB_PASSWORD", "s3cret");
            assertThrows(IllegalStateException.class, () -> validate(new String[] {PROFILE}, List.of(SELF), goodEnvironment(), env), host);
        }
        for (String port : new String[] {"", "abc", "33950x", " 33950"}) {
            Map<String, String> env = Map.of("TEST_DB_HOST", "127.0.0.1", "TEST_DB_PORT", port, "TEST_DB_USER", "tester", "TEST_DB_PASSWORD", "s3cret");
            assertThrows(IllegalStateException.class, () -> validate(new String[] {PROFILE}, List.of(SELF), goodEnvironment(), env), port);
        }
        assertThrows(IllegalStateException.class, () -> validate(new String[] {PROFILE}, List.of(SELF),
                goodEnvironment().withProperty("spring.datasource.username", "kaknnea"), goodEnv()));
        assertThrows(IllegalStateException.class, () -> validate(new String[] {PROFILE}, List.of(SELF),
                goodEnvironment().withProperty("spring.flyway.url", "jdbc:mysql://127.0.0.1:3306/phannyy"), goodEnv()));
        assertThrows(IllegalStateException.class, () -> validate(new String[] {PROFILE}, List.of(SELF),
                new MockEnvironment().withProperty("spring.datasource.username", "tester").withProperty("spring.datasource.password", "s3cret"), goodEnv()),
                "no datasource URL resolved at all");
    }

    @Test
    void thePlaceholderCredentialPair_isRefusedBeforeAnyDatasourceExists_evenWhenExplicit() {
        Map<String, String> env = Map.of("TEST_DB_HOST", "127.0.0.1", "TEST_DB_PORT", "33950", "TEST_DB_USER", "kaknnea", "TEST_DB_PASSWORD", "kaknnea");
        MockEnvironment resolved = new MockEnvironment().withProperty("spring.datasource.url", URL)
                .withProperty("spring.datasource.username", "kaknnea").withProperty("spring.datasource.password", "kaknnea");
        // validate() only reads the environment and throws; no ConfigurableApplicationContext, bean, datasource or Flyway is involved
        IllegalStateException e = assertThrows(IllegalStateException.class, () -> validate(new String[] {PROFILE}, List.of(SELF), resolved, env));
        assertFalse(String.valueOf(e.getMessage()).contains("kaknnea"));
    }

    @Test
    void missingCredentials_areRefused_andAValidExplicitPairNeedsNoDatabase() {
        Map<String, String> noUser = Map.of("TEST_DB_HOST", "127.0.0.1", "TEST_DB_PORT", "33950", "TEST_DB_PASSWORD", "s3cret");
        Map<String, String> noPassword = Map.of("TEST_DB_HOST", "127.0.0.1", "TEST_DB_PORT", "33950", "TEST_DB_USER", "tester");
        assertThrows(IllegalStateException.class, () -> validate(new String[] {PROFILE}, List.of(SELF), goodEnvironment(), noUser));
        assertThrows(IllegalStateException.class, () -> validate(new String[] {PROFILE}, List.of(SELF), goodEnvironment(), noPassword));
        assertDoesNotThrow(() -> validate(new String[] {PROFILE}, List.of(SELF), goodEnvironment(), goodEnv()));
    }

    @Test
    void extraTestPropertiesThatDoNotTouchTheDatasource_changeNothing() {
        assertDoesNotThrow(() -> validate(new String[] {PROFILE}, List.of(SELF),
                goodEnvironment().withProperty("spring.jpa.properties.hibernate.generate_statistics", "true"), goodEnv()));
    }

    @Test
    void messagesNeverContainThePasswordValue() {
        IllegalStateException e = assertThrows(IllegalStateException.class,
                () -> validate(new String[] {PROFILE}, List.of(SELF), goodEnvironment().withProperty("spring.datasource.password", "other-secret"), goodEnv()));
        assertFalse(String.valueOf(e.getMessage()).contains("s3cret") || String.valueOf(e.getMessage()).contains("other-secret"));
    }

    // ── Flyway user/password/url through every property source (real Spring property resolution) ──

    /** A StandardEnvironment whose "systemEnvironment" and "systemProperties" are synthetic maps, plus the good datasource as the lowest source. */
    private static StandardEnvironment resolved(Map<String, Object> osEnv, Map<String, Object> sysProps, Map<String, Object> application) {
        StandardEnvironment environment = new StandardEnvironment();
        environment.getPropertySources().replace(StandardEnvironment.SYSTEM_ENVIRONMENT_PROPERTY_SOURCE_NAME,
                new SystemEnvironmentPropertySource(StandardEnvironment.SYSTEM_ENVIRONMENT_PROPERTY_SOURCE_NAME, osEnv));
        environment.getPropertySources().replace(StandardEnvironment.SYSTEM_PROPERTIES_PROPERTY_SOURCE_NAME,
                new MapPropertySource(StandardEnvironment.SYSTEM_PROPERTIES_PROPERTY_SOURCE_NAME, sysProps));
        Map<String, Object> app = new java.util.HashMap<>(Map.of("spring.datasource.url", URL, "spring.datasource.username", "tester",
                "spring.datasource.password", "s3cret"));
        app.putAll(application);
        environment.getPropertySources().addLast(new MapPropertySource("application", app));
        return environment;
    }

    private static final Map<String, Object> NONE = Map.of();

    private static IllegalStateException refused(StandardEnvironment environment) {
        IllegalStateException e = assertThrows(IllegalStateException.class,
                () -> validate(new String[] {PROFILE}, List.of(SELF), environment, goodEnv()));
        String message = String.valueOf(e.getMessage());
        assertFalse(message.contains("syn-fw-") || message.contains("s3cret") || message.contains("syn-other"), "no value in: " + message);
        return e;
    }

    private static void validate(String[] locations, List<ContextCustomizer> customizers, StandardEnvironment environment, Map<String, String> env) {
        DisposableTestContextGuard.validate(DisposableTestContextGuardTest.class, locations, customizers, SELF, environment, env);
    }

    @Test
    void noFlywayOverrides_inAnyPropertySource_areAccepted() {
        assertDoesNotThrow(() -> validate(new String[] {PROFILE}, List.of(SELF), resolved(NONE, NONE, NONE), goodEnv()));
        // unrelated Flyway and datasource-adjacent properties are not Flyway connection overrides
        assertDoesNotThrow(() -> validate(new String[] {PROFILE}, List.of(SELF),
                resolved(Map.of("SPRING_FLYWAY_CLEAN_DISABLED", "false"), Map.of("spring.flyway.locations", "classpath:db/migration"),
                        Map.of("spring.flyway.enabled", "true", "spring.flyway.baseline-on-migrate", "false")), goodEnv()));
    }

    @Test
    void flywayUser_flywayPassword_andBoth_inApplicationProperties_areRefused() {
        assertTrue(refused(resolved(NONE, NONE, Map.of("spring.flyway.user", "syn-fw-user"))).getMessage().contains("spring.flyway.user"));
        assertTrue(refused(resolved(NONE, NONE, Map.of("spring.flyway.password", "syn-fw-pass"))).getMessage().contains("spring.flyway.password"));
        refused(resolved(NONE, NONE, Map.of("spring.flyway.user", "syn-fw-user", "spring.flyway.password", "syn-fw-pass")));
        refused(resolved(NONE, NONE, Map.of("spring.flyway.user", "")));
    }

    @Test
    void flywayOverrides_asOsEnvironmentVariables_areRefused() {
        assertTrue(refused(resolved(Map.of("SPRING_FLYWAY_USER", "syn-fw-user"), NONE, NONE)).getMessage().contains("spring.flyway.user"));
        assertTrue(refused(resolved(Map.of("SPRING_FLYWAY_PASSWORD", "syn-fw-pass"), NONE, NONE)).getMessage().contains("spring.flyway.password"));
        assertTrue(refused(resolved(Map.of("SPRING_FLYWAY_URL", "jdbc:mysql://127.0.0.1:3306/syn-other"), NONE, NONE)).getMessage()
                .contains("spring.flyway.url"));
    }

    @Test
    void flywayOverrides_asSystemProperties_areRefused() {
        refused(resolved(NONE, Map.of("spring.flyway.user", "syn-fw-user"), NONE));
        refused(resolved(NONE, Map.of("spring.flyway.password", "syn-fw-pass"), NONE));
        refused(resolved(NONE, Map.of("spring.flyway.url", "jdbc:mysql://127.0.0.1:3306/syn-other"), NONE));
    }

    @Test
    void conflictingDatasourceConfiguration_inHigherPrecedenceSources_isStillRefused() {
        refused(resolved(Map.of("SPRING_DATASOURCE_URL", "jdbc:mysql://127.0.0.1:3306/syn-other"), NONE, NONE));
        refused(resolved(NONE, Map.of("spring.datasource.url", "jdbc:mysql://10.0.0.5:33950/kaknnea_pos_test"), NONE));
        refused(resolved(Map.of("SPRING_DATASOURCE_USERNAME", "syn-other"), NONE, NONE));
        refused(resolved(NONE, Map.of("spring.datasource.password", "syn-other"), NONE));
    }

    @Test
    void theGuard_readsOnlyTheEnvironment_soNoDatasourceOrFlywayBeanCanExistBeforeTheRefusal() {
        // validate() receives nothing but an Environment: it cannot create a datasource or run Flyway before it throws
        refused(resolved(NONE, Map.of("spring.flyway.user", "syn-fw-user"), NONE));
        // the context initializer variant touches only getEnvironment() on the context
        ConfigurableApplicationContext context = mock(ConfigurableApplicationContext.class);
        when(context.getEnvironment()).thenReturn(resolved(NONE, NONE, Map.of("spring.flyway.user", "syn-fw-user")));
        if (System.getenv("TEST_DB_PORT") == null) {
            assertThrows(IllegalStateException.class, () -> new DisposableTestEndpoint.Guard().initialize(context));
            org.mockito.Mockito.verify(context).getEnvironment();
            org.mockito.Mockito.verifyNoMoreInteractions(context);
        }
    }

    @Test
    void aContextThatDoesNotLoadTheTestProfile_suchAsTheTestcontainersOne_isNotJudgedByTheGuard() {
        // ApplicationIntegrationTest (DYNAMIC_DATASOURCE in TestGuardInventoryTest) loads no application-test.properties: untouched
        assertDoesNotThrow(() -> validate(new String[0], List.of(SELF), resolved(NONE, NONE, Map.of("spring.flyway.user", "syn-fw-user")), Map.of()));
    }

    // ── @DynamicPropertySource ordering ──────────────────────────────────

    @Test
    void onlyAnActiveDynamicPropertySourceCanAffectTheGuardOrder() {
        ContextCustomizer dynamic = new DynamicPropertiesContextCustomizer();
        assertDoesNotThrow(() -> validate(TestClassWithDynamicProperties.class, new String[] {PROFILE}, List.of(dynamic, SELF),
                goodEnvironment(), goodEnv()));
        IllegalStateException e = assertThrows(IllegalStateException.class,
                () -> validate(TestClassWithDynamicProperties.class, new String[] {PROFILE}, List.of(SELF, dynamic), goodEnvironment(),
                        goodEnv()));
        assertTrue(e.getMessage().contains("@DynamicPropertySource"));
        // Spring also includes an empty customizer when no test method declares @DynamicPropertySource.
        assertDoesNotThrow(() -> validate(new String[] {PROFILE}, List.of(SELF, dynamic), goodEnvironment(), goodEnv()));
        // without the test profile the ordering does not matter
        assertDoesNotThrow(() -> validate(new String[0], List.of(SELF, dynamic), goodEnvironment(), Map.of()));
    }

    // ── identity and the Spring contract ─────────────────────────────────

    @Test
    void theFactory_returnsOneStatelessCustomizer_equalToEveryOther_soContextCachingIsUnchanged() {
        DisposableTestContextGuard factory = new DisposableTestContextGuard();
        ContextCustomizer first = factory.createContextCustomizer(String.class, List.of());
        ContextCustomizer second = new DisposableTestContextGuard().createContextCustomizer(Integer.class, List.of());
        assertNotNull(first);
        assertSame(first, second);
        assertEquals(first, second);
        assertEquals(first.hashCode(), second.hashCode());
        assertEquals(1, new HashSet<>(List.of(first, second)).size(), "a set of customizers (the context cache key) holds it once");
        assertFalse(first.equals(new DynamicPropertiesContextCustomizer()));
        assertFalse(first.equals(null));
        assertEquals(Integer.MAX_VALUE, factory.getOrder());
    }

    @Test
    void customizeContext_readsTheMergedConfiguration_andRefusesWhenTheProcessEnvironmentIsNotExplicit() {
        // the real process environment of a plain unit-test run has no TEST_DB_* variables, so a test-profile context must be refused
        ConfigurableApplicationContext context = mock(ConfigurableApplicationContext.class);
        when(context.getEnvironment()).thenReturn(goodEnvironment());
        MergedContextConfiguration merged = mock(MergedContextConfiguration.class);
        doReturn(DisposableTestContextGuardTest.class).when(merged).getTestClass();
        when(merged.getPropertySourceLocations()).thenReturn(new String[] {PROFILE});
        when(merged.getContextCustomizers()).thenReturn(Set.of(SELF));
        if (System.getenv("TEST_DB_PORT") == null) {
            assertThrows(IllegalStateException.class, () -> SELF.customizeContext(context, merged));
        }
        // the same mocks without the profile file: untouched
        MergedContextConfiguration other = mock(MergedContextConfiguration.class);
        doReturn(DisposableTestContextGuardTest.class).when(other).getTestClass();
        when(other.getPropertySourceLocations()).thenReturn(new String[0]);
        when(other.getContextCustomizers()).thenReturn(Collections.emptySet());
        assertDoesNotThrow(() -> SELF.customizeContext(context, other));
    }

    // ── Batch 1: registered, exactly once ────────────────────────────────

    @Test
    void theGuardFactory_isRegisteredExactlyOnce_andTheRegistrationFileHoldsNothingElse() throws IOException, URISyntaxException {
        ClassLoader loader = DisposableTestContextGuardTest.class.getClassLoader();
        List<String> registered = SpringFactoriesLoader.loadFactoryNames(ContextCustomizerFactory.class, loader);
        assertEquals(1, registered.stream().filter(DisposableTestContextGuard.class.getName()::equals).count(), "registered factories: " + registered);
        Path testClasses = Path.of(DisposableTestContextGuardTest.class.getProtectionDomain().getCodeSource().getLocation().toURI());
        List<URL> fromTestClasses = new ArrayList<>();
        for (URL resource : Collections.list(loader.getResources("META-INF/spring.factories"))) {
            if ("file".equals(resource.getProtocol()) && Path.of(resource.toURI()).startsWith(testClasses)) {
                fromTestClasses.add(resource);
            }
        }
        assertEquals(1, fromTestClasses.size(), "exactly one spring.factories in the test classes: " + fromTestClasses);
        Properties entries = new Properties();
        try (InputStream in = fromTestClasses.get(0).openStream()) {
            entries.load(in);
        }
        assertEquals(1, entries.size(), "the registration file holds exactly one key: " + entries.keySet());
        assertEquals(DisposableTestContextGuard.class.getName(), entries.getProperty(ContextCustomizerFactory.class.getName()).trim(),
                "one factory class, no comma-separated extras");
    }
}
