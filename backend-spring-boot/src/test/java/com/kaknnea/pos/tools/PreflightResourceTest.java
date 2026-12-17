package com.kaknnea.pos.tools;

import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertNotNull;

import java.io.InputStream;
import java.nio.file.Files;
import java.nio.file.Path;
import org.junit.jupiter.api.Test;

/**
 * The release runs the pre-flight from INSIDE the release image ({@code MigrateMain preflight}), because the deploy host does not
 * have the repository. The image carries a copy of {@code release-prep/preflight_readonly.sql} as a classpath resource; this
 * test keeps the copy identical to the file people read and run by hand, so the two can never drift.
 */
class PreflightResourceTest {

    @Test
    void theCopyInsideTheJarIsByteForByteTheReleasePrepFile() throws Exception {
        Path documentedPath = Path.of("..", "arch", "release-prep", "preflight_readonly.sql");
        if (!Files.exists(documentedPath)) {
            documentedPath = Path.of("..", "release-prep", "preflight_readonly.sql");
        }
        byte[] documented = Files.readAllBytes(documentedPath);
        try (InputStream in = MigrateMain.class.getResourceAsStream("/preflight/preflight_readonly.sql")) {
            assertNotNull(in, "src/main/resources/preflight/preflight_readonly.sql is missing");
            assertArrayEquals(documented, in.readAllBytes(),
                    "copy it again: cp MenaLeabTest/arch/release-prep/preflight_readonly.sql MenaLeabTest/backend-spring-boot/src/main/resources/preflight/");
        }
    }
}
