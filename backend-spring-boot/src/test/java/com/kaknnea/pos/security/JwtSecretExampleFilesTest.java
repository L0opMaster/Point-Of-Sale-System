package com.kaknnea.pos.security;

import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.junit.jupiter.api.Assumptions.assumeTrue;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.util.ArrayList;
import java.util.List;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import java.util.stream.Stream;
import org.junit.jupiter.api.Test;

/**
 * Database-free: no committed example environment file, checklist or document may carry a {@code JWT_SECRET=value} that the
 * application would accept as a signing key. Each assignment is run through the real startup validation; an empty value, an
 * unfilled {@code <placeholder>}, a too-short value or a listed known-bad value is refused, so an operator who copies the
 * example without filling it in gets a startup failure instead of a public signing key. Failures report file and line only,
 * never the value. Skipped (not failed) when the repository root around the module cannot be located.
 */
class JwtSecretExampleFilesTest {

    private static final Pattern ASSIGNMENT = Pattern.compile("JWT_SECRET\\s*=([^`\\r\\n]*)");
    /** In shell scripts only a real assignment at the start of a line counts; the same text in code (sed, printf) does not. */
    private static final Pattern SHELL_ASSIGNMENT = Pattern.compile("^\\s*(?:export\\s+)?JWT_SECRET\\s*=([^\\r\\n]*)$");

    private static Path repositoryRoot() {
        Path dir = Paths.get("").toAbsolutePath();
        for (int i = 0; i < 6 && dir != null; i++, dir = dir.getParent()) {
            if (Files.exists(dir.resolve("MAINTENANCE.md")) && Files.isDirectory(dir.resolve("MenaLeabTest"))) {
                return dir;
            }
        }
        return null;
    }

    private static boolean accepted(String value) {
        try {
            JwtUtil.requireValidSecret(value);
            return true;
        } catch (IllegalStateException refused) {
            return false;
        }
    }

    private static List<Path> candidateFiles(Path root) throws IOException {
        List<Path> files = new ArrayList<>();
        try (Stream<Path> top = Files.list(root)) {
            top.filter(Files::isRegularFile).filter(p -> {
                String name = p.getFileName().toString();
                return name.endsWith(".md") || name.startsWith(".env") || name.startsWith("docker-compose");
            }).forEach(files::add);
        }
        for (String sub : new String[] {"docs", "scripts", "deploy", "MenaLeabTest/backend-spring-boot"}) {
            Path dir = root.resolve(sub);
            if (Files.isDirectory(dir)) {
                try (Stream<Path> walk = Files.walk(dir, sub.equals("MenaLeabTest/backend-spring-boot") ? 1 : 3)) {
                    walk.filter(Files::isRegularFile).filter(p -> {
                        String name = p.getFileName().toString();
                        return name.endsWith(".md") || name.endsWith(".sh") || name.endsWith(".yml") || name.startsWith(".env");
                    }).forEach(files::add);
                }
            }
        }
        return files;
    }

    @Test
    void noCommittedExampleCarriesAJwtSecretTheApplicationWouldAccept() throws IOException {
        Path root = repositoryRoot();
        assumeTrue(root != null, "repository root not found from the module directory");

        List<String> offenders = new ArrayList<>();
        int checked = 0;
        for (Path file : candidateFiles(root)) {
            List<String> lines;
            try {
                lines = Files.readAllLines(file, StandardCharsets.UTF_8);
            } catch (IOException | RuntimeException unreadable) {
                continue; // not a text file
            }
            for (int i = 0; i < lines.size(); i++) {
                Matcher m = (file.getFileName().toString().endsWith(".sh") ? SHELL_ASSIGNMENT : ASSIGNMENT).matcher(lines.get(i));
                while (m.find()) {
                    String rest = m.group(1).trim();
                    if (rest.startsWith("$")) {
                        continue; // a variable reference such as ${JWT_SECRET}, not a literal value
                    }
                    checked++;
                    // as a parser that keeps inline comments would read it, and as Compose / dotenv (comment stripped) would
                    int comment = rest.indexOf(" #");
                    String withoutComment = comment >= 0 ? rest.substring(0, comment).trim() : rest;
                    if (accepted(rest) || accepted(withoutComment)) {
                        offenders.add(root.relativize(file) + ":" + (i + 1));
                    }
                }
            }
        }
        assertTrue(checked > 0, "expected to find JWT_SECRET example assignments to check");
        assertTrue(offenders.isEmpty(), "these example lines carry a JWT secret the application would accept: " + offenders);
    }
}
