package com.kaknnea.pos.config;

import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.mockito.Mockito.doThrow;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;

import org.flywaydb.core.Flyway;
import org.flywaydb.core.api.FlywayException;
import org.junit.jupiter.api.Test;

/**
 * What the application does with Flyway when it starts. Default (local, dev, tests): migrate, as always. With
 * {@code FLYWAY_MIGRATE_ON_STARTUP=false} (production): never migrate, only VALIDATE, so a database with a pending, failed or
 * altered migration stops the start-up instead of being changed by the app.
 */
class FlywayStartupStrategyTest {

    @Test
    void migrateOnStartupTrue_migrates() {
        Flyway flyway = mock(Flyway.class);
        new FlywayStartupStrategy(true).migrate(flyway);
        verify(flyway).migrate();
        verify(flyway, never()).validate();
    }

    @Test
    void migrateOnStartupFalse_onlyValidates_andNeverMigrates() {
        Flyway flyway = mock(Flyway.class);
        new FlywayStartupStrategy(false).migrate(flyway);
        verify(flyway).validate();
        verify(flyway, never()).migrate();
    }

    @Test
    void migrateOnStartupFalse_aValidationFailure_stopsStartUp() {
        Flyway flyway = mock(Flyway.class);
        doThrow(new FlywayException("Detected resolved migration not applied to database: 152")).when(flyway).validate();
        assertThrows(FlywayException.class, () -> new FlywayStartupStrategy(false).migrate(flyway));
        verify(flyway, never()).migrate();
    }
}
