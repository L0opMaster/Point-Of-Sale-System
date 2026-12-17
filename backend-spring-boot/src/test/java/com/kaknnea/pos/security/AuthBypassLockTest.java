package com.kaknnea.pos.security;

import static org.junit.jupiter.api.Assertions.assertDoesNotThrow;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import org.junit.jupiter.api.Test;

/** The dev switches that remove authorization may run only on a local/dev profile against a loopback database. */
class AuthBypassLockTest {

    private static final String LOCAL_DB = "jdbc:mysql://localhost:3306/pos";
    private static final String REMOTE_DB = "jdbc:mysql://db.internal.example:3306/pos";

    @Test
    void nothingIsCheckedWhenNoBypassIsOn() {
        assertDoesNotThrow(() -> AuthBypassLock.verify(false, false, new String[] {"prod"}, REMOTE_DB));
    }

    @Test
    void aBypassOnALocalProfileWithALoopbackDatabaseIsAllowed() {
        assertDoesNotThrow(() -> AuthBypassLock.verify(true, true, new String[] {"local"}, LOCAL_DB));
        assertDoesNotThrow(() -> AuthBypassLock.verify(false, true, new String[] {"dev"}, "jdbc:mysql://127.0.0.1:3307/x"));
        assertDoesNotThrow(() -> AuthBypassLock.verify(false, true, new String[] {"dev"}, "jdbc:mysql://[::1]:3306/x"));
    }

    @Test
    void aBypassOnAProductionProfileIsRefused() {
        assertThrows(IllegalStateException.class, () -> AuthBypassLock.verify(true, false, new String[] {"prod"}, LOCAL_DB));
        assertThrows(IllegalStateException.class, () -> AuthBypassLock.verify(false, true, new String[] {}, LOCAL_DB));
    }

    @Test
    void aBypassAgainstANonLoopbackDatabaseIsRefusedEvenOnALocalProfile() {
        assertThrows(IllegalStateException.class, () -> AuthBypassLock.verify(true, true, new String[] {"local"}, REMOTE_DB));
        assertThrows(IllegalStateException.class, () -> AuthBypassLock.verify(false, true, new String[] {"dev"}, "jdbc:mysql://localhost.evil.example/x"));
    }

    @Test
    void theStartupCheckStopsTheApplicationContextForAProductionProfile() {
        var runner = new org.springframework.boot.test.context.runner.ApplicationContextRunner()
                .withUserConfiguration(AuthBypassLock.Startup.class)
                .withPropertyValues("spring.datasource.url=" + LOCAL_DB);
        runner.withPropertyValues("app.dev.disable-auth=true", "spring.profiles.active=prod")
                .run(ctx -> assertTrue(ctx.getStartupFailure() != null && ctx.getStartupFailure().getMessage() != null));
        runner.withPropertyValues("app.dev.disable-auth=true", "spring.profiles.active=local")
                .run(ctx -> assertTrue(ctx.getStartupFailure() == null));
        runner.run(ctx -> assertTrue(ctx.getStartupFailure() == null)); // no bypass: nothing to refuse
    }

    @Test
    void theMessageNamesTheSettingsAndNeverTheJdbcUrl() {
        IllegalStateException e = assertThrows(IllegalStateException.class,
                () -> AuthBypassLock.verify(true, false, new String[] {"prod"}, "jdbc:mysql://user:secretpw@db.example/x"));
        assertTrue(e.getMessage().contains("app.dev.disable-auth"));
        assertTrue(!e.getMessage().contains("secretpw"));
    }
}
