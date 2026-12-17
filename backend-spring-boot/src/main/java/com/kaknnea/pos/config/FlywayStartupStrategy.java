package com.kaknnea.pos.config;

import org.flywaydb.core.Flyway;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.autoconfigure.flyway.FlywayMigrationStrategy;
import org.springframework.stereotype.Component;

/**
 * What the application does with Flyway when it starts.
 *
 * <ul>
 *   <li>{@code app.flyway.migrate-on-startup=true} (the default; local, dev and tests): migrate, exactly as Spring Boot does by
 *       itself.</li>
 *   <li>{@code false} (production: {@code FLYWAY_MIGRATE_ON_STARTUP=false}): the schema is changed OUT OF BAND, before the new
 *       version starts, by {@link com.kaknnea.pos.tools.MigrateMain}. The application then never migrates; it only
 *       <b>validates</b>: it refuses to start when a migration is pending, failed or no longer matches its file, so a missed
 *       migration step stops the release instead of being run silently by the application (with a 100-second health wait
 *       around it).</li>
 * </ul>
 */
@Component
public class FlywayStartupStrategy implements FlywayMigrationStrategy {

    private final boolean migrateOnStartup;

    public FlywayStartupStrategy(@Value("${app.flyway.migrate-on-startup:true}") boolean migrateOnStartup) {
        this.migrateOnStartup = migrateOnStartup;
    }

    @Override
    public void migrate(Flyway flyway) {
        if (migrateOnStartup) {
            flyway.migrate();
        } else {
            // Flyway's default ignore pattern is "*:future", so a PENDING migration fails validation: that is what stops the start.
            flyway.validate();
        }
    }
}
