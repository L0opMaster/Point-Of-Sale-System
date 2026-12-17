package com.kaknnea.pos.controller;

import java.util.ArrayList;
import java.util.Collection;
import java.util.List;
import java.util.Map;
import org.springframework.context.ConfigurableApplicationContext;
import org.springframework.core.Ordered;
import org.springframework.core.env.Environment;
import org.springframework.core.annotation.AnnotatedElementUtils;
import org.springframework.test.context.ContextConfigurationAttributes;
import org.springframework.test.context.ContextCustomizer;
import org.springframework.test.context.ContextCustomizerFactory;
import org.springframework.test.context.DynamicPropertySource;
import org.springframework.test.context.MergedContextConfiguration;
import org.springframework.util.ReflectionUtils;

/**
 * A global guard for every Spring test context that loads {@code application-test.properties}. REGISTERED in Batch 1 under
 * {@code org.springframework.test.context.ContextCustomizerFactory} in {@code src/test/resources/META-INF/spring.factories}
 * (exactly one entry); {@link DisposableTestContextGuardTest} asserts the registration.
 *
 * <p>Contract:
 * <ul>
 *   <li>Spring asks every registered factory once per test class that creates a test context (plain unit tests never do);
 *       a {@code null} customizer is skipped, the others are collected in a set that is part of the context cache key.
 *       This factory always returns the same stateless customizer, so contexts keep being shared exactly as before.</li>
 *   <li>Spring Boot wraps every customizer in {@code SpringBootContextLoader$ContextCustomizerAdapter}, an
 *       {@code ApplicationContextInitializer} that runs in {@code SpringApplication.applyInitializers}, after the environment
 *       (test property sources included) is built and before {@code refreshContext} creates any bean, datasource or Flyway.</li>
 *   <li>Whether a context is subject to the guard is decided from the MERGED configuration Spring will actually use
 *       ({@link MergedContextConfiguration#getPropertySourceLocations()} contains {@code application-test.properties}),
 *       not from test class names or annotations. A context that does not load that file (for example the Testcontainers
 *       test) is left alone.</li>
 *   <li>If the test class declares {@code @DynamicPropertySource} and its customizer would run AFTER this one, the guard could not
 *       see the final values, so it refuses (fail closed) instead of guessing. An empty dynamic-properties customizer has no
 *       effect and does not change the endpoint being checked.</li>
 * </ul>
 * The actual endpoint rules are those of {@link DisposableTestEndpoint}.
 */
public final class DisposableTestContextGuard implements ContextCustomizerFactory, Ordered {

    static final String TEST_PROFILE_FILE = "application-test.properties";
    private static final String DYNAMIC_PROPERTIES_CUSTOMIZER = "DynamicPropertiesContextCustomizer";

    @Override
    public ContextCustomizer createContextCustomizer(Class<?> testClass, List<ContextConfigurationAttributes> configAttributes) {
        return Customizer.INSTANCE;
    }

    /** As late as the ordering allows; ties keep the loading order, which is why the dynamic-properties check below exists. */
    @Override
    public int getOrder() {
        return Ordered.LOWEST_PRECEDENCE;
    }

    /** True when one of the merged property-source locations is the risky test profile file. */
    static boolean usesTestProfile(String[] locations) {
        if (locations == null) {
            return false;
        }
        for (String location : locations) {
            if (location != null && (location.equals(TEST_PROFILE_FILE) || location.endsWith("/" + TEST_PROFILE_FILE)
                    || location.endsWith(":" + TEST_PROFILE_FILE))) {
                return true;
            }
        }
        return false;
    }

    /**
     * The whole decision, free of any Spring context so it can be unit-tested.
     *
     * @param testClass   test class whose declared dynamic property methods determine whether the dynamic customizer is active
     * @param locations   merged property-source locations of the test context
     * @param customizers the context customizers of that merged configuration, in application order
     * @param self        this guard's customizer (identified by identity or equality)
     * @param environment the environment of the context being prepared
     * @param sysEnv      the process environment
     */
    static void validate(Class<?> testClass, String[] locations, Collection<? extends ContextCustomizer> customizers, ContextCustomizer self,
            Environment environment, Map<String, String> sysEnv) {
        if (!usesTestProfile(locations)) {
            return;
        }
        boolean hasDynamicProperties = hasDynamicPropertySource(testClass);
        boolean selfSeen = false;
        for (ContextCustomizer customizer : new ArrayList<>(customizers)) {
            if (customizer == self || customizer.equals(self)) {
                selfSeen = true;
            } else if (customizer.getClass().getName().contains(DYNAMIC_PROPERTIES_CUSTOMIZER) && !selfSeen && hasDynamicProperties) {
                continue; // applied before this guard: its values are already in the environment the guard reads
            } else if (customizer.getClass().getName().contains(DYNAMIC_PROPERTIES_CUSTOMIZER) && hasDynamicProperties) {
                throw new IllegalStateException("refusing to run a DB-backed test: @DynamicPropertySource would be applied after the "
                        + "endpoint guard, so the guard cannot see the final datasource values");
            }
        }
        DisposableTestEndpoint.verifyResolved(sysEnv, environment);
    }

    /** Stateless, so equal to every other instance: contexts that used to share a cache entry still do. */
    static final class Customizer implements ContextCustomizer {
        static final Customizer INSTANCE = new Customizer();

        private Customizer() {
        }

        @Override
        public void customizeContext(ConfigurableApplicationContext context, MergedContextConfiguration mergedConfig) {
            validate(mergedConfig.getTestClass(), mergedConfig.getPropertySourceLocations(), mergedConfig.getContextCustomizers(), this,
                    context.getEnvironment(), System.getenv());
        }

        @Override
        public boolean equals(Object other) {
            return other instanceof Customizer;
        }

        @Override
        public int hashCode() {
            return Customizer.class.hashCode();
        }
    }

    private static boolean hasDynamicPropertySource(Class<?> testClass) {
        return java.util.Arrays.stream(ReflectionUtils.getUniqueDeclaredMethods(testClass))
                .anyMatch(method -> AnnotatedElementUtils.hasAnnotation(method, DynamicPropertySource.class));
    }
}
