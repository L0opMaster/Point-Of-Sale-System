package com.kaknnea.pos.security;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import io.jsonwebtoken.JwtException;
import java.nio.charset.StandardCharsets;
import java.util.Base64;
import java.util.List;
import java.util.Map;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.BeanCreationException;
import org.springframework.boot.env.YamlPropertySourceLoader;
import org.springframework.context.annotation.AnnotationConfigApplicationContext;
import org.springframework.core.env.AbstractEnvironment;
import org.springframework.core.env.MapPropertySource;
import org.springframework.core.env.PropertySource;
import org.springframework.core.io.ClassPathResource;

/**
 * Database-free and web-free: the startup validation of the JWT signing secret ({@link JwtUtil}). Only fake, test-only
 * secrets are used here. The real known-bad values are stored in {@link JwtUtil} only as hashes, so the denylist logic is
 * exercised with a synthetic fixture; {@code JwtSecretExampleFilesTest} checks the committed example files.
 */
class JwtUtilSecretValidationTest {

    /** 64 ASCII bytes, clearly not a real secret. */
    private static final String VALID = "UNIT-TEST-ONLY-fake-signing-secret-0123456789-abcdefghijklmnopq";
    private static final String OTHER_VALID = "ANOTHER-UNIT-TEST-ONLY-fake-secret-9876543210-zyxwvutsrqponmlkj";

    private static JwtUtil util(String secret) {
        return new JwtUtil(secret, "kaknnea-pos", 60);
    }

    private static String messageOf(Runnable action) {
        IllegalStateException e = assertThrows(IllegalStateException.class, action::run);
        return e.getMessage();
    }

    // ── refusals ────────────────────────────────────────────────────────

    @Test
    void aMissingSecret_isRefused_withActionableMessage() {
        String message = messageOf(() -> util(null));

        assertTrue(message.contains("JWT_SECRET") && message.contains("app.jwt.secret"), message);
        assertTrue(message.contains("openssl rand"), message);
    }

    @Test
    void aBlankSecret_isRefused() {
        for (String blank : new String[] {"", " ", "   \t\n"}) {
            messageOf(() -> util(blank));
        }
    }

    @Test
    void aSecretShorterThan32Bytes_isRefused_andOneOf32BytesIsAccepted() {
        String thirtyOne = "x".repeat(31);
        String message = messageOf(() -> util(thirtyOne));
        assertTrue(message.contains("32"), message);
        assertFalse(message.contains(thirtyOne), "the supplied value must never appear in the message");

        assertNotNull(util("y".repeat(32)), "exactly 32 bytes meets the HS256 minimum");
    }

    @Test
    void theMinimumIsMeasuredInBytes_notCharacters() {
        // 16 two-byte characters = 32 bytes: accepted although it is only 16 characters long
        String sixteenTwoByteChars = "é".repeat(16);
        assertEquals(32, sixteenTwoByteChars.getBytes(StandardCharsets.UTF_8).length);
        assertNotNull(util(sixteenTwoByteChars));

        // 31 characters of which one is two bytes = 32 bytes: accepted; 30 ASCII + nothing else = 30 bytes: refused
        assertNotNull(util("a".repeat(30) + "é"));
        messageOf(() -> util("é".repeat(15)));
    }

    /** A synthetic stand-in for a "known bad" value: the real ones are stored only as hashes and never repeated here. */
    private static final String FIXTURE_KNOWN_BAD = "SYNTHETIC-KNOWN-BAD-VALUE-for-unit-tests-only-0123456789";
    private static final java.util.Set<String> FIXTURE_HASHES =
            java.util.Set.of(JwtUtil.sha256Hex(FIXTURE_KNOWN_BAD.toLowerCase(java.util.Locale.ROOT)));

    @Test
    void theKnownPlaceholderList_holdsOnlyHashes_notTheValues() {
        assertFalse(JwtUtil.KNOWN_PLACEHOLDER_SHA256.isEmpty());
        for (String entry : JwtUtil.KNOWN_PLACEHOLDER_SHA256) {
            assertTrue(entry.matches("[0-9a-f]{64}"), "every entry is a SHA-256 hex digest");
        }
    }

    @Test
    void aListedValue_isRefused_inAnyCaseAndWithSurroundingWhitespace_withoutEchoingIt() {
        for (String variant : new String[] {FIXTURE_KNOWN_BAD, FIXTURE_KNOWN_BAD.toUpperCase(), "  " + FIXTURE_KNOWN_BAD + "\n"}) {
            IllegalStateException e = assertThrows(IllegalStateException.class,
                    () -> JwtUtil.requireValidSecret(variant, FIXTURE_HASHES));
            assertTrue(e.getMessage().contains("known placeholder"), e.getMessage());
            assertFalse(e.getMessage().toLowerCase().contains(FIXTURE_KNOWN_BAD.toLowerCase()), "the value must never appear in the message");
        }
        assertNotNull(JwtUtil.requireValidSecret(VALID, FIXTURE_HASHES), "an unlisted value is still accepted");
    }

    @Test
    void anUnfilledAngleBracketInstruction_isRefused_inEveryShapeTheDocumentationUsed() {
        String[] shapes = {
                "<generate with: openssl rand -base64 48>",
                "<generate with: openssl rand -base64 48>   # required, at least 32 bytes, unique per environment",
                "  <generate with: openssl rand -base64 48>  ",
                "<32_char_minimum>",
                "<paste-generated-secret-here>",
                "<" + "x".repeat(40) + ">",
                "<fill in a long random secret here, at least thirty-two bytes>"};
        for (String shape : shapes) {
            IllegalStateException e = assertThrows(IllegalStateException.class, () -> JwtUtil.requireValidSecret(shape));
            assertTrue(e.getMessage().contains("unfilled placeholder"), "shape of " + shape.length() + " chars: " + e.getMessage());
            assertFalse(e.getMessage().contains(shape.trim()), "the value must never appear in the message");
        }
    }

    @Test
    void legitimateHighEntropySecrets_areNotCaughtByTheShapeRule() {
        // base64 (as 'openssl rand -base64 48' prints), hex, and values that merely contain or start with an angle bracket
        for (String legitimate : new String[] {
                "Zk3v9Q+fJ0b2Yw7XnT1uPaL8sRcE4hGdMiOqAx5VtBy6NjUo/KlWz2SeHr1CgDf=",
                "9f86d081884c7d659a2feaa0c55ad015a3bf4f1b2b0b822cd15d6c15b0f00a08",
                "abc<def>ghijklmnopqrstuvwxyz0123456789ABCDEF",
                "<start-of-a-long-random-looking-secret-0123456789-ZZ",
                "long-random-looking-secret-0123456789-ZZ-end>"}) {
            assertNotNull(JwtUtil.requireValidSecret(legitimate), "must be accepted: " + legitimate.length() + " chars");
        }
    }

    // ── a valid secret keeps the existing HS256 behavior ────────────────

    @Test
    void aValidSecret_signsAndVerifiesAnHs256Token_withTheSameClaims() {
        JwtUtil jwt = util(VALID);

        String token = jwt.generateToken("cashier@example.com", List.of("CASHIER"), List.of("POS_SALE"), "terminal-1");
        JwtUtil.JwtUser user = jwt.parse(token);

        assertEquals("cashier@example.com", user.email());
        assertEquals(List.of("CASHIER"), user.roles());
        assertEquals(List.of("POS_SALE"), user.permissions());
        assertEquals("terminal-1", user.terminalId());

        String header = new String(Base64.getUrlDecoder().decode(token.split("\\.")[0]), StandardCharsets.UTF_8);
        assertTrue(header.contains("\"alg\":\"HS256\""), "tokens are still HS256");
    }

    @Test
    void aTokenSignedWithAnotherSecret_isRejected() {
        String foreign = util(OTHER_VALID).generateToken("a@example.com", List.of("OWNER"), List.of(), null);

        assertThrows(JwtException.class, () -> util(VALID).parse(foreign));
    }

    // ── startup: the bean cannot be created with an invalid configuration ─

    /** The real application.yml as the only property source besides what the test adds: no OS environment leaks in. */
    private static AnnotationConfigApplicationContext contextWith(Map<String, Object> environment) throws Exception {
        AnnotationConfigApplicationContext context = new AnnotationConfigApplicationContext();
        context.setEnvironment(new AbstractEnvironment() { });
        for (PropertySource<?> source : new YamlPropertySourceLoader().load("application", new ClassPathResource("application.yml"))) {
            context.getEnvironment().getPropertySources().addLast(source);
        }
        context.getEnvironment().getPropertySources().addFirst(new MapPropertySource("test-environment", environment));
        context.register(JwtUtil.class);
        return context;
    }

    private static Throwable rootCause(Throwable t) {
        while (t.getCause() != null && t.getCause() != t) {
            t = t.getCause();
        }
        return t;
    }

    @Test
    void theShippedConfiguration_hasNoBuiltInSecret_soAContextWithoutJwtSecretFailsToStart() throws Exception {
        try (AnnotationConfigApplicationContext context = contextWith(Map.of())) {
            BeanCreationException e = assertThrows(BeanCreationException.class, context::refresh);
            Throwable cause = rootCause(e);
            assertTrue(cause instanceof IllegalStateException, String.valueOf(cause));
            assertTrue(cause.getMessage().contains("not configured"), cause.getMessage());
        }
    }

    @Test
    void aBlankTooShortOrPlaceholderSecret_failsStartupWithoutEchoingIt() throws Exception {
        String placeholder = "<generate with: openssl rand -base64 48>";
        for (String bad : new String[] {"", "  ", "short-secret", placeholder}) {
            try (AnnotationConfigApplicationContext context = contextWith(Map.of("JWT_SECRET", bad))) {
                BeanCreationException e = assertThrows(BeanCreationException.class, context::refresh, "secret: <" + bad.length() + " chars>");
                String all = String.valueOf(rootCause(e).getMessage()) + e.getMessage();
                if (!bad.isBlank()) {
                    assertFalse(all.toLowerCase().contains(bad.toLowerCase()), "the supplied secret must not appear in the failure");
                }
            }
        }
    }

    @Test
    void aValidJwtSecretFromTheEnvironment_startsTheBean_andIsUsedToSign() throws Exception {
        try (AnnotationConfigApplicationContext context = contextWith(Map.of("JWT_SECRET", VALID))) {
            context.refresh();

            JwtUtil bean = context.getBean(JwtUtil.class);
            String token = bean.generateToken("owner@example.com", List.of("OWNER"), List.of("ADMIN"), null);
            assertEquals("owner@example.com", util(VALID).parse(token).email());
        }
    }
}
