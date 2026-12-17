package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.lang.annotation.Retention;
import java.lang.annotation.RetentionPolicy;
import java.net.URISyntaxException;
import java.nio.file.Path;
import java.util.EnumMap;
import java.util.List;
import java.util.Map;
import java.util.stream.Collectors;
import org.junit.jupiter.api.Test;
import org.springframework.boot.test.autoconfigure.web.servlet.WebMvcTest;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.test.context.ContextConfiguration;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.springframework.test.context.TestPropertySource;

/**
 * No database, no Spring context, no Docker: the inventory of DB-backed Spring tests and their guards (enforcing since Batch 1).
 * The fixtures below are annotated like real tests but have NO test methods, so no runner ever executes them.
 */
class TestGuardInventoryTest {

    @Retention(RetentionPolicy.RUNTIME)
    @TestPropertySource(locations = "classpath:application-test.properties")
    @interface UsesTestProfile {
    }

    @SpringBootTest
    @TestPropertySource(locations = "classpath:application-test.properties")
    static class RiskyUnguarded {
    }

    @SpringBootTest
    @TestPropertySource(locations = "classpath:application-test.properties", properties = "spring.jpa.properties.hibernate.generate_statistics=true")
    static class RiskyWithExtraProperties {
    }

    @SpringBootTest
    @UsesTestProfile
    static class RiskyComposedAnnotation {
    }

    static class RiskyInherited extends RiskyUnguarded {
    }

    @SpringBootTest
    @TestPropertySource(locations = "classpath:application-test.properties")
    @ContextConfiguration(initializers = DisposableTestEndpoint.Guard.class)
    static class RiskyPerClassGuard {
    }

    @SpringBootTest
    static class DefaultDatasource {
    }

    @SpringBootTest
    @TestPropertySource(locations = "classpath:some-other.properties")
    static class OtherPropertiesFile {
    }

    @SpringBootTest
    static class DynamicOnly {
        @DynamicPropertySource
        static void properties(DynamicPropertyRegistry registry) {
        }
    }

    @WebMvcTest
    static class WebSlice {
    }

    static class PlainUnit {
    }

    private static TestGuardInventory.Category category(Class<?> type, boolean global) {
        return TestGuardInventory.classify(type, global).category();
    }

    @Test
    void aTestProfileClassWithoutAGuard_isFlagged_inEveryAnnotationShape() {
        for (Class<?> type : List.of(RiskyUnguarded.class, RiskyWithExtraProperties.class, RiskyComposedAnnotation.class, RiskyInherited.class)) {
            assertEquals(TestGuardInventory.Category.NEEDS_GUARD_TEST_PROFILE, category(type, false), type.getSimpleName());
        }
    }

    @Test
    void aPerClassGuard_orARegisteredGlobalGuard_isRecognised() {
        assertEquals(TestGuardInventory.Category.GUARDED, category(RiskyPerClassGuard.class, false));
        for (Class<?> type : List.of(RiskyUnguarded.class, RiskyComposedAnnotation.class, RiskyInherited.class)) {
            assertEquals(TestGuardInventory.Category.GUARDED, category(type, true), type.getSimpleName());
        }
    }

    @Test
    void aSpringContextWithoutTheProfileFile_isNotCalledSafe_unlessItsDatasourceIsDynamic() {
        assertEquals(TestGuardInventory.Category.NEEDS_GUARD_DEFAULT_DATASOURCE, category(DefaultDatasource.class, false));
        assertEquals(TestGuardInventory.Category.NEEDS_GUARD_DEFAULT_DATASOURCE, category(OtherPropertiesFile.class, false));
        assertEquals(TestGuardInventory.Category.NEEDS_GUARD_DEFAULT_DATASOURCE, category(DefaultDatasource.class, true), "the global guard does not cover contexts without the profile file");
        assertEquals(TestGuardInventory.Category.DYNAMIC_DATASOURCE, category(DynamicOnly.class, false));
    }

    @Test
    void nonSpringClassesAndWebSlices_needNoDatasourceGuard() {
        assertEquals(TestGuardInventory.Category.NO_DATASOURCE, category(PlainUnit.class, false));
        assertEquals(TestGuardInventory.Category.NO_DATASOURCE, category(WebSlice.class, false));
    }

    @Test
    void aClassNamedIntegrationTest_isClassifiedByItsConfiguration_notItsName() throws ClassNotFoundException {
        // the real Testcontainers test: no profile file, dynamic datasource -> its own category, neither "guarded" nor "unguarded profile"
        // (loaded by name without initialization: the class is package-private in another package)
        Class<?> containerTest = Class.forName("com.kaknnea.pos.ApplicationIntegrationTest", false, TestGuardInventoryTest.class.getClassLoader());
        TestGuardInventory.Entry container = TestGuardInventory.classify(containerTest, false);
        assertEquals(TestGuardInventory.Category.DYNAMIC_DATASOURCE, container.category());
        assertFalse(container.unguarded());
    }

    @Test
    void theFailureMessage_namesEachUnguardedClassAndItsSourcePath() {
        List<TestGuardInventory.Entry> entries = List.of(TestGuardInventory.classify(RiskyUnguarded.class, false),
                TestGuardInventory.classify(DefaultDatasource.class, false), TestGuardInventory.classify(RiskyPerClassGuard.class, false));
        List<TestGuardInventory.Entry> unguarded = TestGuardInventory.unguarded(entries);
        assertEquals(2, unguarded.size());
        String message = TestGuardInventory.failureMessage(unguarded);
        assertTrue(message.contains("(2)"), message);
        assertTrue(message.contains(RiskyUnguarded.class.getName()), message);
        assertTrue(message.contains(DefaultDatasource.class.getName()), message);
        assertTrue(message.contains("src/test/java/com/kaknnea/pos/controller/TestGuardInventoryTest.java"), message);
        assertFalse(message.contains(RiskyPerClassGuard.class.getName()), message);
    }

    @Test
    void theSourcePath_ofANestedClass_isTheOutermostFile() throws ClassNotFoundException {
        assertEquals("src/test/java/com/kaknnea/pos/controller/TestGuardInventoryTest.java", TestGuardInventory.sourcePath(RiskyUnguarded.class));
        assertEquals("src/test/java/com/kaknnea/pos/ApplicationIntegrationTest.java", TestGuardInventory.sourcePath(
                Class.forName("com.kaknnea.pos.ApplicationIntegrationTest", false, TestGuardInventoryTest.class.getClassLoader())));
    }

    // ── the real compiled test classes ──────────────────────────────────

    private static Path testClasses() throws URISyntaxException {
        return Path.of(TestGuardInventoryTest.class.getProtectionDomain().getCodeSource().getLocation().toURI());
    }

    @Test
    void theRealInventory_isCompleteAndTheKnownClassesAreClassifiedAsAudited() throws URISyntaxException {
        Path dir = testClasses();
        boolean global = TestGuardInventory.globalGuardRegistered(dir);
        List<TestGuardInventory.Entry> entries = TestGuardInventory.scan(dir, TestGuardInventoryTest.class.getClassLoader(), global);
        assertFalse(entries.isEmpty());
        Map<TestGuardInventory.Category, Long> counts = new EnumMap<>(TestGuardInventory.Category.class);
        entries.forEach(entry -> counts.merge(entry.category(), 1L, Long::sum));
        System.out.println("TEST GUARD INVENTORY (global guard registered: " + global + "): " + entries.size() + " test classes, " + counts);
        assertFalse(counts.containsKey(TestGuardInventory.Category.UNLOADABLE), TestGuardInventory.failureMessage(TestGuardInventory.unguarded(entries)));
        Map<String, TestGuardInventory.Entry> byName = entries.stream().collect(Collectors.toMap(TestGuardInventory.Entry::className, e -> e));
        // the two classes guarded by DisposableTestEndpoint.Guard
        for (String name : List.of("SupplierInvoiceNumberConstraintIntegrationTest", "SupplierInvoiceNumberEditRaceIntegrationTest")) {
            assertEquals(TestGuardInventory.Category.GUARDED, byName.get("com.kaknnea.pos.controller." + name).category(), name);
        }
        // the migration test's own endpoint check runs inside test methods, after Spring has loaded the context: not a recognized guard
        TestGuardInventory.Entry migration = byName.get("com.kaknnea.pos.controller.SupplierInvoiceNumberMigrationIntegrationTest");
        assertNotNull(migration);
        assertEquals(global ? TestGuardInventory.Category.GUARDED : TestGuardInventory.Category.NEEDS_GUARD_TEST_PROFILE, migration.category());
        // the Testcontainers test is classified from its configuration
        assertEquals(TestGuardInventory.Category.DYNAMIC_DATASOURCE, byName.get("com.kaknnea.pos.ApplicationIntegrationTest").category());
        // plain unit tests are present and need nothing
        assertEquals(TestGuardInventory.Category.NO_DATASOURCE, byName.get("com.kaknnea.pos.controller.DisposableTestEndpointTest").category());
    }

    /**
     * ENFORCEMENT, on by default since Batch 1: every Spring test that loads {@code application-test.properties} must have a
     * recognized guard (the registered global {@link DisposableTestContextGuard} or a per-class initializer), and every other
     * Spring test must have a dynamic datasource. A new unguarded class fails the build with its class name and source path.
     */
    @Test
    void enforcement_everyDbBackedSpringTestHasARecognizedGuard() throws URISyntaxException {
        Path dir = testClasses();
        boolean global = TestGuardInventory.globalGuardRegistered(dir);
        assertTrue(global, "the global guard must be registered in META-INF/spring.factories of the test classpath");
        List<TestGuardInventory.Entry> entries = TestGuardInventory.scan(dir, TestGuardInventoryTest.class.getClassLoader(), global);
        List<TestGuardInventory.Entry> unguarded = TestGuardInventory.unguarded(entries);
        assertTrue(unguarded.isEmpty(), TestGuardInventory.failureMessage(unguarded));
    }
}
