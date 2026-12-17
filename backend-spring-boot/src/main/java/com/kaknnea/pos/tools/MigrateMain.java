package com.kaknnea.pos.tools;

import java.io.IOException;
import java.io.InputStream;
import java.io.PrintStream;
import java.nio.charset.StandardCharsets;
import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.ResultSet;
import java.sql.ResultSetMetaData;
import java.sql.SQLException;
import java.sql.Statement;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import org.flywaydb.core.Flyway;
import org.flywaydb.core.api.MigrationInfo;
import org.flywaydb.core.api.MigrationInfoService;
import org.flywaydb.core.api.output.ValidateResult;

/**
 * The one-off, out-of-band migration command. It lives in the application jar, so it carries exactly the migration files of the
 * release it belongs to, but it starts no web server, no scheduler and no Spring context: it only talks to the database.
 *
 * <pre>
 *   java -cp app.jar -Dloader.main=com.kaknnea.pos.tools.MigrateMain \
 *        org.springframework.boot.loader.launch.PropertiesLauncher [migrate|validate|info|repair]
 * </pre>
 *
 * Configuration is the application's own: {@code DB_URL}, {@code DB_USER}, {@code DB_PASSWORD} (environment). Optional
 * {@code FLYWAY_TARGET} (a version, for a rehearsal or a staged release; default: latest).
 *
 * <ul>
 *   <li>{@code migrate} (default): apply the pending migrations. Validates first (Flyway's own rule). Exit 0 on success.</li>
 *   <li>{@code validate}: change nothing; exit 1 if a migration is pending, failed or altered.</li>
 *   <li>{@code info}: print the migration table; change nothing.</li>
 *   <li>{@code preflight [--details]}: run the read-only pre-flight (release-prep/preflight_readonly.sql, carried in the jar) and
 *       print its summary rows; exit 1 if any check is a BLOCKER (or a statement fails). {@code --details} also prints the
 *       offending rows, which can hold business data (invoice numbers): do not use it where the output is kept.</li>
 *   <li>{@code repair}: remove the FAILED rows of a migration that stopped and realign checksums. Run it only after the cause was
 *       fixed by hand (see ROLLBACK_PLAN.md).</li>
 * </ul>
 * Exit codes: 0 done, 1 the database or a migration refused, 2 bad usage or missing configuration. Nothing here ever prints the
 * password: the URL, user and password are not echoed, and an exception text is scrubbed of the password before it is shown.
 */
public final class MigrateMain {

    private MigrateMain() {}

    public static void main(String[] args) {
        System.exit(run(System.getenv(), args, System.out, System.err));
    }

    /** Runs a command; testable (no System.exit, no global state). */
    public static int run(Map<String, String> env, String[] args, PrintStream out, PrintStream err) {
        String command = args.length == 0 ? "migrate" : args[0].toLowerCase(Locale.ROOT);
        if (!java.util.Set.of("migrate", "validate", "info", "repair", "preflight").contains(command)) {
            err.println("Unknown command '" + command + "'. Use one of: migrate, validate, info, repair, preflight.");
            return 2;
        }
        String url = env.get("DB_URL");
        String user = env.get("DB_USER");
        String password = env.get("DB_PASSWORD");
        if (isBlank(url) || isBlank(user) || password == null) {
            err.println("DB_URL, DB_USER and DB_PASSWORD must be set in the environment (the same variables the application uses).");
            return 2;
        }
        if (command.equals("preflight")) {
            return preflight(url, user, password, args.length > 1 && args[1].equals("--details"), out, err);
        }
        try {
            var configuration = Flyway.configure().dataSource(url, user, password).locations("classpath:db/migration");
            String target = env.get("FLYWAY_TARGET");
            if (!isBlank(target) && !"latest".equalsIgnoreCase(target.trim())) {
                configuration.target(target.trim());
            }
            Flyway flyway = configuration.load();
            switch (command) {
                case "migrate" -> {
                    var result = flyway.migrate();
                    out.println(result.migrationsExecuted == 0
                            ? "Nothing to migrate: schema is already at version " + describe(flyway.info()) + "."
                            : "Applied " + result.migrationsExecuted + " migration(s): schema is now at version "
                                    + describe(flyway.info()) + ".");
                }
                case "validate" -> {
                    ValidateResult result = flyway.validateWithResult();
                    if (!result.validationSuccessful) {
                        StringBuilder why = new StringBuilder(result.errorDetails == null ? String.valueOf(result.getAllErrorMessages()) : result.errorDetails.errorMessage);
                        if (result.invalidMigrations != null) {
                            // which migrations: e.g. "Detected resolved migration not applied to database" = still pending
                            result.invalidMigrations.forEach(m -> why.append("\n  - version ").append(m.version).append(" (").append(m.description)
                                    .append("): ").append(m.errorDetails == null ? "invalid" : m.errorDetails.errorMessage));
                        }
                        err.println("INVALID: " + scrub(why.toString(), password));
                        return 1;
                    }
                    out.println("Schema is valid at version " + describe(flyway.info()) + "; nothing is pending.");
                }
                case "info" -> {
                    for (MigrationInfo m : flyway.info().all()) {
                        out.println(String.format("%-8s %-9s %s", m.getVersion() == null ? "(repeat)" : m.getVersion().getVersion(),
                                m.getState().getDisplayName().toLowerCase(Locale.ROOT), m.getDescription()));
                    }
                }
                case "repair" -> {
                    var result = flyway.repair();
                    out.println("Repair done: " + result.migrationsDeleted.size() + " failed row(s) removed, "
                            + result.migrationsAligned.size() + " checksum(s) realigned.");
                }
                default -> throw new IllegalStateException(command);
            }
            return 0;
        } catch (RuntimeException e) {
            err.println("FAILED (" + command + "): " + scrub(firstLines(e), password));
            return 1;
        }
    }

    /** The read-only pre-flight. The connection is read-only AND every statement must be a SELECT: it cannot change data. */
    private static int preflight(String url, String user, String password, boolean details, PrintStream out, PrintStream err) {
        try (Connection connection = DriverManager.getConnection(url, user, password)) {
            connection.setReadOnly(true);
            int blockers = 0;
            int reviews = 0;
            try (Statement statement = connection.createStatement()) {
                for (String sql : preflightStatements()) {
                    if (!sql.regionMatches(true, 0, "SELECT", 0, 6)) {
                        throw new IllegalStateException("the pre-flight file holds a statement that is not a SELECT");
                    }
                    try (ResultSet rs = statement.executeQuery(sql)) {
                        ResultSetMetaData md = rs.getMetaData();
                        List<String> labels = new ArrayList<>();
                        for (int i = 1; i <= md.getColumnCount(); i++) {
                            labels.add(md.getColumnLabel(i).toLowerCase(Locale.ROOT));
                        }
                        int verdictAt = labels.indexOf("verdict") + 1;
                        int foundAt = labels.indexOf("found") + 1;
                        int whatAt = labels.indexOf("what") + 1;
                        while (rs.next()) {
                            String id = rs.getString(1);
                            if (verdictAt > 0) {
                                String verdict = rs.getString(verdictAt);
                                blockers += "BLOCKER".equals(verdict) ? 1 : 0;
                                reviews += "REVIEW".equals(verdict) ? 1 : 0;
                                out.println(String.format("%-6s %-8s %s | %s", id, verdict, rs.getString(foundAt), rs.getString(whatAt)));
                            } else if (details || id.equals("P11")) {
                                List<String> cells = new ArrayList<>();
                                for (int i = 1; i <= md.getColumnCount(); i++) {
                                    cells.add(String.valueOf(rs.getString(i)));
                                }
                                out.println(String.join(" | ", cells));
                            }
                        }
                    }
                }
            }
            out.println("PREFLIGHT: " + blockers + " blocker(s), " + reviews + " to review.");
            return blockers > 0 ? 1 : 0;
        } catch (SQLException | RuntimeException e) {
            // a failing statement means the schema is not what the release expects: treat it as a blocker
            err.println("FAILED (preflight): " + scrub(firstLines(e), password));
            return 1;
        }
    }

    /** The statements of the bundled file: comment lines dropped, split at each statement-ending semicolon. */
    private static List<String> preflightStatements() {
        try (InputStream in = MigrateMain.class.getResourceAsStream("/preflight/preflight_readonly.sql")) {
            if (in == null) {
                throw new IllegalStateException("preflight/preflight_readonly.sql is not in this build");
            }
            StringBuilder sb = new StringBuilder();
            for (String line : new String(in.readAllBytes(), StandardCharsets.UTF_8).split("\n")) {
                if (!line.trim().startsWith("--")) {
                    sb.append(line).append('\n');
                }
            }
            List<String> statements = new ArrayList<>();
            for (String part : sb.toString().split(";\\s*\\n")) {
                String t = part.trim();
                if (t.endsWith(";")) {
                    t = t.substring(0, t.length() - 1).trim();
                }
                if (!t.isEmpty()) {
                    statements.add(t);
                }
            }
            return statements;
        } catch (IOException e) {
            throw new IllegalStateException("cannot read the bundled pre-flight file", e);
        }
    }

    private static String describe(MigrationInfoService info) {
        MigrationInfo current = info.current();
        return current == null || current.getVersion() == null ? "(none)" : current.getVersion().getVersion();
    }

    private static boolean isBlank(String s) {
        return s == null || s.isBlank();
    }

    private static String firstLines(Throwable e) {
        String message = String.valueOf(e.getMessage());
        Throwable cause = e.getCause();
        if (cause != null && cause.getMessage() != null && !message.contains(cause.getMessage())) {
            message += " | " + cause.getMessage();
        }
        return message.length() > 1500 ? message.substring(0, 1500) + "..." : message;
    }

    /** Never let the password reach a screen or a log. */
    private static String scrub(String text, String password) {
        if (text == null) {
            return "";
        }
        return password == null || password.isEmpty() ? text : text.replace(password, "***");
    }
}
