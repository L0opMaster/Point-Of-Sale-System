package com.kaknnea.pos.controller;

import java.io.IOException;
import java.lang.reflect.Method;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Comparator;
import java.util.List;
import java.util.stream.Collectors;
import java.util.stream.Stream;
import org.junit.jupiter.api.RepeatedTest;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.TestFactory;
import org.junit.jupiter.params.ParameterizedTest;
import org.springframework.boot.test.autoconfigure.jdbc.JdbcTest;
import org.springframework.boot.test.autoconfigure.orm.jpa.DataJpaTest;
import org.springframework.boot.test.autoconfigure.web.servlet.WebMvcTest;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.core.annotation.AnnotatedElementUtils;
import org.springframework.core.annotation.MergedAnnotation;
import org.springframework.core.annotation.MergedAnnotations;
import org.springframework.core.annotation.MergedAnnotations.SearchStrategy;
import org.springframework.test.context.ContextConfiguration;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.context.DynamicPropertySource;
import org.springframework.util.ReflectionUtils;

/**
 * Database-free inventory of the compiled test classes (no Spring context, no JDBC, no Docker): which Spring integration
 * tests would reach a datasource through {@code application-test.properties}, and is each one covered by a recognized
 * endpoint guard? Classes are loaded WITHOUT initialization and examined with reflection and Spring's annotation utilities,
 * so meta-annotations, inheritance and composed annotations are handled, and no class list is hard-coded.
 *
 * <p>Recognized guard: either the class declares {@code @ContextConfiguration(initializers = DisposableTestEndpoint.Guard.class)}
 * (checked on the merged annotation), or the global {@link DisposableTestContextGuard} factory is registered in the test
 * classpath's {@code META-INF/spring.factories}. A guard that only runs inside test methods (as the migration test's own
 * endpoint check does) is NOT recognized, because Spring has already loaded the context by then.
 */
final class TestGuardInventory {

    enum Category {
        /** Not a Spring test (or a Spring test slice with no datasource). */
        NO_DATASOURCE,
        /** Loads application-test.properties and is covered by a recognized guard. */
        GUARDED,
        /** Loads application-test.properties and is NOT covered by a recognized guard. */
        NEEDS_GUARD_TEST_PROFILE,
        /** A Spring context without application-test.properties and without dynamic properties: application.yml's default datasource. */
        NEEDS_GUARD_DEFAULT_DATASOURCE,
        /** A Spring context whose datasource comes from @DynamicPropertySource (for example a Testcontainers database). */
        DYNAMIC_DATASOURCE,
        /** The class could not be loaded for inspection. */
        UNLOADABLE
    }

    record Entry(String className, String sourcePath, Category category, String why) {
        boolean unguarded() {
            return category == Category.NEEDS_GUARD_TEST_PROFILE || category == Category.NEEDS_GUARD_DEFAULT_DATASOURCE
                    || category == Category.UNLOADABLE;
        }
    }

    private TestGuardInventory() {
    }

    /** True when the compiled test classpath registers the global guard factory (Batch 1 and later). */
    static boolean globalGuardRegistered(Path testClassesDir) {
        Path factories = testClassesDir.resolve("META-INF/spring.factories");
        try {
            return Files.isRegularFile(factories)
                    && Files.readString(factories, StandardCharsets.UTF_8).contains(DisposableTestContextGuard.class.getName());
        } catch (IOException e) {
            throw new IllegalStateException("cannot read " + factories, e);
        }
    }

    static boolean hasTestMethod(Class<?> type) {
        for (Method method : ReflectionUtils.getUniqueDeclaredMethods(type)) {
            if (AnnotatedElementUtils.hasAnnotation(method, Test.class) || AnnotatedElementUtils.hasAnnotation(method, ParameterizedTest.class)
                    || AnnotatedElementUtils.hasAnnotation(method, RepeatedTest.class) || AnnotatedElementUtils.hasAnnotation(method, TestFactory.class)) {
                return true;
            }
        }
        return false;
    }

    /** Classification of ONE class (test methods are not required here; {@link #scan} filters on them). */
    static Entry classify(Class<?> type, boolean globalGuardActive) {
        String path = sourcePath(type);
        MergedAnnotations annotations = MergedAnnotations.from(type, SearchStrategy.TYPE_HIERARCHY);
        boolean sliceWithoutDatasource = annotations.isPresent(WebMvcTest.class);
        boolean spring = annotations.isPresent(SpringBootTest.class) || annotations.isPresent(DataJpaTest.class)
                || annotations.isPresent(JdbcTest.class) || annotations.isPresent(ContextConfiguration.class) || sliceWithoutDatasource;
        if (!spring || sliceWithoutDatasource) {
            return new Entry(type.getName(), path, Category.NO_DATASOURCE, sliceWithoutDatasource ? "web slice without a datasource" : "no Spring context");
        }
        boolean testProfile = annotations.stream(TestPropertySource.class)
                .flatMap(annotation -> Arrays.stream(annotation.getStringArray("locations")))
                .anyMatch(location -> DisposableTestContextGuard.usesTestProfile(new String[] {location}));
        if (testProfile) {
            boolean perClass = annotations.stream(ContextConfiguration.class)
                    .flatMap(annotation -> Arrays.stream(annotation.getClassArray("initializers")))
                    .anyMatch(DisposableTestEndpoint.Guard.class::equals);
            if (perClass) {
                return new Entry(type.getName(), path, Category.GUARDED, "ContextConfiguration initializer DisposableTestEndpoint.Guard");
            }
            if (globalGuardActive) {
                return new Entry(type.getName(), path, Category.GUARDED, "global DisposableTestContextGuard is registered");
            }
            return new Entry(type.getName(), path, Category.NEEDS_GUARD_TEST_PROFILE, "loads " + DisposableTestContextGuard.TEST_PROFILE_FILE
                    + " (host/port/credentials default to 127.0.0.1:3310 and kaknnea/kaknnea, Flyway may clean) with no guard that runs before the context");
        }
        boolean dynamic = ReflectionUtils.getUniqueDeclaredMethods(type).length > 0 && Arrays.stream(ReflectionUtils.getUniqueDeclaredMethods(type))
                .anyMatch(method -> AnnotatedElementUtils.hasAnnotation(method, DynamicPropertySource.class));
        if (dynamic) {
            return new Entry(type.getName(), path, Category.DYNAMIC_DATASOURCE, "datasource properties come from @DynamicPropertySource");
        }
        return new Entry(type.getName(), path, Category.NEEDS_GUARD_DEFAULT_DATASOURCE,
                "a Spring context without " + DisposableTestContextGuard.TEST_PROFILE_FILE + " or dynamic properties: application.yml's default datasource applies");
    }

    /** "src/test/java/pkg/Outer.java" for the top-level class that contains {@code type}. */
    static String sourcePath(Class<?> type) {
        Class<?> top = type;
        while (top.getEnclosingClass() != null) {
            top = top.getEnclosingClass();
        }
        return "src/test/java/" + top.getName().replace('.', '/') + ".java";
    }

    /** Every top-level compiled class under {@code testClassesDir} that has a JUnit test method, classified. */
    static List<Entry> scan(Path testClassesDir, ClassLoader loader, boolean globalGuardActive) {
        List<Entry> entries = new ArrayList<>();
        try (Stream<Path> files = Files.walk(testClassesDir)) {
            List<Path> classFiles = files.filter(p -> p.toString().endsWith(".class")).sorted().collect(Collectors.toList());
            for (Path file : classFiles) {
                String relative = testClassesDir.relativize(file).toString();
                String name = relative.substring(0, relative.length() - ".class".length()).replace(java.io.File.separatorChar, '.');
                if (name.contains("$") || name.endsWith("package-info") || name.endsWith("module-info")) {
                    continue;
                }
                try {
                    Class<?> type = Class.forName(name, false, loader);
                    if (hasTestMethod(type)) {
                        entries.add(classify(type, globalGuardActive));
                    }
                } catch (Throwable failure) {
                    entries.add(new Entry(name, "src/test/java/" + name.replace('.', '/') + ".java", Category.UNLOADABLE,
                            "could not be loaded for inspection: " + failure));
                }
            }
        } catch (IOException e) {
            throw new IllegalStateException("cannot scan " + testClassesDir, e);
        }
        entries.sort(Comparator.comparing(Entry::className));
        return entries;
    }

    static List<Entry> unguarded(List<Entry> entries) {
        return entries.stream().filter(Entry::unguarded).collect(Collectors.toList());
    }

    /** A message that names every offending class and its source path. */
    static String failureMessage(List<Entry> unguarded) {
        StringBuilder message = new StringBuilder("DB-backed Spring tests without a recognized endpoint guard (" + unguarded.size() + "):");
        for (Entry entry : unguarded) {
            message.append("\n  - ").append(entry.className()).append("  [").append(entry.sourcePath()).append("]  ").append(entry.category())
                    .append(": ").append(entry.why());
        }
        return message.toString();
    }
}
