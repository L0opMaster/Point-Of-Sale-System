package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertDoesNotThrow;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.util.HashMap;
import java.util.Map;
import org.junit.jupiter.api.Test;

/** No database, no Spring context, no Flyway: the pure rules of {@link DisposableTestEndpoint}. */
class DisposableTestEndpointTest {

    private static final String URL = "jdbc:mysql://127.0.0.1:33950/kaknnea_pos_test?useSSL=false&allowPublicKeyRetrieval=true&serverTimezone=UTC&createDatabaseIfNotExist=true";

    private static Map<String, String> env(String host, String port, String user, String password) {
        Map<String, String> env = new HashMap<>();
        if (host != null) env.put("TEST_DB_HOST", host);
        if (port != null) env.put("TEST_DB_PORT", port);
        if (user != null) env.put("TEST_DB_USER", user);
        if (password != null) env.put("TEST_DB_PASSWORD", password);
        return env;
    }

    private static Map<String, String> good() {
        return env("127.0.0.1", "33950", "tester", "s3cret");
    }

    @Test
    void anAllowedDisposableEndpoint_isAccepted() {
        assertEquals("127.0.0.1:33950", DisposableTestEndpoint.endpoint("127.0.0.1", "33950"));
        assertEquals("127.0.0.1:1024", DisposableTestEndpoint.endpoint("127.0.0.1", "1024"));
        assertEquals("127.0.0.1:65535", DisposableTestEndpoint.endpoint("127.0.0.1", "65535"));
        assertEquals("127.0.0.1:33950", DisposableTestEndpoint.verifyEnvironment(good()));
    }

    @Test
    void ports3306And3310_areRejected() {
        for (String port : new String[] {"3306", "3310"}) {
            assertThrows(IllegalStateException.class, () -> DisposableTestEndpoint.endpoint("127.0.0.1", port), port);
        }
    }

    @Test
    void nonLoopbackOrMalformedHosts_areRejected_andThereIsNoDefaultHost() {
        for (String host : new String[] {null, "", " ", "localhost", "0.0.0.0", "10.0.0.5", "db.example.com", "127.0.0.2", "::1", " 127.0.0.1", "127.0.0.1 ", "127.0.0.1:3306"}) {
            assertThrows(IllegalStateException.class, () -> DisposableTestEndpoint.endpoint(host, "33950"), String.valueOf(host));
        }
    }

    @Test
    void blankMalformedPaddedOrOutOfRangePorts_areRejected_andThereIsNoDefaultPort() {
        for (String port : new String[] {null, "", " ", "abc", "33950x", "+33950", "033950", " 33950", "33950 ", "0", "-1", "80", "1023", "65536", "99999999999", "33.950"}) {
            assertThrows(IllegalStateException.class, () -> DisposableTestEndpoint.endpoint("127.0.0.1", port), String.valueOf(port));
        }
    }

    @Test
    void missingOrBlankCredentials_areRejected() {
        assertThrows(IllegalStateException.class, () -> DisposableTestEndpoint.verifyEnvironment(env("127.0.0.1", "33950", null, "s3cret")));
        assertThrows(IllegalStateException.class, () -> DisposableTestEndpoint.verifyEnvironment(env("127.0.0.1", "33950", "tester", null)));
        assertThrows(IllegalStateException.class, () -> DisposableTestEndpoint.verifyEnvironment(env("127.0.0.1", "33950", "", "s3cret")));
        assertThrows(IllegalStateException.class, () -> DisposableTestEndpoint.verifyEnvironment(env("127.0.0.1", "33950", "tester", " ")));
        assertThrows(IllegalStateException.class, () -> DisposableTestEndpoint.verifyEnvironment(env("127.0.0.1", "33950", " tester", "s3cret")));
    }

    @Test
    void aResolvedDatasourceThatMatchesTheValidatedEndpoint_isAccepted() {
        assertDoesNotThrow(() -> DisposableTestEndpoint.verifyResolved(good(), URL, "tester", "s3cret", null, null, null));
    }

    @Test
    void aResolvedDatasourceThatDiffersFromTheValidatedEndpoint_isRejected() {
        for (String url : new String[] {
                null, "",
                "jdbc:mysql://127.0.0.1:3310/kaknnea_pos_test?x=1",              // the old shared port (the default in application-test.properties)
                "jdbc:mysql://127.0.0.1:3306/kaknnea_pos_test?x=1",
                "jdbc:mysql://127.0.0.1:33951/kaknnea_pos_test?x=1",             // another port than TEST_DB_PORT
                "jdbc:mysql://localhost:33950/kaknnea_pos_test?x=1",
                "jdbc:mysql://127.0.0.1:33950/phannyy?x=1",                       // another database
                "jdbc:mysql://127.0.0.1:33950/kaknnea_pos_test_other?x=1",
                "jdbc:mysql://127.0.0.1:33950,10.0.0.5:3306/kaknnea_pos_test",   // an extra host
                "jdbc:mysql://127.0.0.1:33950/kaknnea_pos_test?a=1,2",
                "jdbc:mysql://user@127.0.0.1:33950/kaknnea_pos_test",
                "jdbc:mysql:replication://127.0.0.1:33950/kaknnea_pos_test",
                "jdbc:mysql://127.0.0.1:339500/kaknnea_pos_test"}) {
            assertThrows(IllegalStateException.class, () -> DisposableTestEndpoint.verifyResolved(good(), url, "tester", "s3cret", null, null, null), String.valueOf(url));
        }
    }

    @Test
    void theBuiltInDefaultCredentials_andAConfiguredFlywayUrl_areRejected() {
        assertThrows(IllegalStateException.class, () -> DisposableTestEndpoint.verifyResolved(good(), URL, "kaknnea", "s3cret", null, null, null));
        assertThrows(IllegalStateException.class, () -> DisposableTestEndpoint.verifyResolved(good(), URL, "tester", "kaknnea", null, null, null));
        assertThrows(IllegalStateException.class, () -> DisposableTestEndpoint.verifyResolved(good(), URL, "tester", "s3cret", "jdbc:mysql://127.0.0.1:3306/phannyy", null, null));
    }

    @Test
    void theDefaultPropertiesFile_whenNothingIsSet_cannotPassTheGuard() {
        // application-test.properties falls back to 127.0.0.1:3310 and kaknnea/kaknnea when TEST_DB_* are unset: refused twice over
        assertThrows(IllegalStateException.class, () -> DisposableTestEndpoint.verifyEnvironment(Map.of()));
        assertThrows(IllegalStateException.class, () -> DisposableTestEndpoint.verifyResolved(Map.of(), "jdbc:mysql://127.0.0.1:3310/kaknnea_pos_test", "kaknnea", "kaknnea", null, null, null));
    }

    @Test
    void theContextInitializerExists_andNeedsNoSpringToBeConstructed() {
        assertNotNull(new DisposableTestEndpoint.Guard());
        assertFalse(DisposableTestEndpoint.Guard.class.isInterface());
    }

    @Test
    void messagesNeverContainThePasswordValue() {
        IllegalStateException e = assertThrows(IllegalStateException.class,
                () -> DisposableTestEndpoint.verifyResolved(env("127.0.0.1", "33950", "tester", "s3cret"), URL, "tester", "other", null, null, null));
        assertFalse(String.valueOf(e.getMessage()).contains("s3cret") || String.valueOf(e.getMessage()).contains("other"));
    }

    // ── credential policy: the placeholder pair of application-test.properties ──

    @Test
    void thePlaceholderCredentialPair_isRejected_evenWhenExplicitlySupplied_andTheMessageNeverEchoesIt() {
        Map<String, String> placeholder = env("127.0.0.1", "33950", "kaknnea", "kaknnea");
        IllegalStateException e = assertThrows(IllegalStateException.class, () -> DisposableTestEndpoint.verifyEnvironment(placeholder));
        assertFalse(String.valueOf(e.getMessage()).contains("kaknnea") || String.valueOf(e.getMessage()).contains("= kaknnea"));
        assertThrows(IllegalStateException.class, () -> DisposableTestEndpoint.verifyResolved(placeholder, URL, "kaknnea", "kaknnea", null, null, null));
    }

    @Test
    void missingUsernameOrPassword_isRejected() {
        assertThrows(IllegalStateException.class, () -> DisposableTestEndpoint.verifyEnvironment(env("127.0.0.1", "33950", null, "s3cret")));
        assertThrows(IllegalStateException.class, () -> DisposableTestEndpoint.verifyEnvironment(env("127.0.0.1", "33950", "tester", null)));
        assertThrows(IllegalStateException.class, () -> DisposableTestEndpoint.verifyEnvironment(env("127.0.0.1", "33950", "", "s3cret")));
        assertThrows(IllegalStateException.class, () -> DisposableTestEndpoint.verifyEnvironment(env("127.0.0.1", "33950", "tester", " ")));
    }

    @Test
    void aValidExplicitCredentialPair_isAccepted_withoutAnyDatabase_andOnlyTheExactPairIsRefused() {
        assertDoesNotThrow(() -> DisposableTestEndpoint.verifyResolved(good(), URL, "tester", "s3cret", null, null, null));
        // narrow rule: one placeholder half on its own is not the placeholder pair
        assertEquals("127.0.0.1:33950", DisposableTestEndpoint.verifyEnvironment(env("127.0.0.1", "33950", "kaknnea", "s3cret")));
        assertEquals("127.0.0.1:33950", DisposableTestEndpoint.verifyEnvironment(env("127.0.0.1", "33950", "tester", "kaknnea")));
    }

    // ── Flyway settings of its own ──────────────────────────────────────

    @Test
    void anyFlywayUrlUserOrPassword_evenBlank_isRejected_andOnlyThePropertyNameIsReported() {
        Object[][] cases = {{"x", null, null, "spring.flyway.url"}, {"", null, null, "spring.flyway.url"},
                {null, "syn-fw-user", null, "spring.flyway.user"}, {null, "", null, "spring.flyway.user"},
                {null, null, "syn-fw-pass", "spring.flyway.password"}, {null, null, "", "spring.flyway.password"},
                {null, "syn-fw-user", "syn-fw-pass", "spring.flyway.user"}};
        for (Object[] c : cases) {
            IllegalStateException e = assertThrows(IllegalStateException.class, () -> DisposableTestEndpoint.verifyResolved(good(), URL,
                    "tester", "s3cret", (String) c[0], (String) c[1], (String) c[2]));
            assertTrue(e.getMessage().contains((String) c[3]), e.getMessage());
            assertFalse(e.getMessage().contains("syn-fw-") || e.getMessage().contains("s3cret"));
        }
    }

    @Test
    void noFlywaySettings_andTheValidatedDatasource_areAccepted() {
        assertDoesNotThrow(() -> DisposableTestEndpoint.verifyResolved(good(), URL, "tester", "s3cret", null, null, null));
    }
}
