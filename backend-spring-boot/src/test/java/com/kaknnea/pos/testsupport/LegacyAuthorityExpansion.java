package com.kaknnea.pos.testsupport;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.TreeMap;
import java.util.TreeSet;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import java.util.stream.Collectors;
import org.springframework.security.core.GrantedAuthority;
import org.springframework.security.core.authority.SimpleGrantedAuthority;

/**
 * A test principal that says {@code PERM_POS_SALE} stands for what that permission is in a MIGRATED database: the legacy row is still there, and
 * V189 - V199 gave the same holder the granular permissions that go with it. The guards no longer list the legacy names (RBAC purge 11.3), so the
 * tests that still name one are given, on the way in, exactly what the migrations granted - read from the migration files, never retyped, so the
 * mapping cannot drift from the real one.
 *
 * <p>What a test principal still cannot do after this is what a migrated user cannot do either: the access the purge really took away.
 * A principal that carries {@link #NO_EXPANSION} is left exactly as it is, to prove that a legacy name alone opens nothing.
 */
public final class LegacyAuthorityExpansion {
    private LegacyAuthorityExpansion() {}

    /** Put this authority on a test principal to switch the expansion off for it. */
    public static final String NO_EXPANSION = "TEST_NO_LEGACY_EXPANSION";

    /**
     * The legacy names V205 / V206 retired: no guard accepts them and no permission row holds them any more, so a principal that names one
     * is given nothing for it - a test that still signs in with one of them proves a lockout, exactly as a real user would get.
     */
    public static final Set<String> RETIRED = Set.of("PRODUCT_MANAGE", "SUPPLIER_MANAGE", "MODIFIER_MANAGE", "TRANSFER_MANAGE",
            "DISCOUNT_MANAGE", "CATEGORY_MANAGE", "INVENTORY_ADJUST");

    private static final Map<String, Set<String>> MAP = load();

    private static Map<String, Set<String>> load() {
        Map<String, Set<String>> m = new TreeMap<>();
        Pattern pair = Pattern.compile("SELECT '([A-Z0-9_]+)' AS old_name, '([A-Z0-9_]+)' AS new_name");
        try (var files = Files.list(Path.of("src/main/resources/db/migration"))) {
            for (Path f : files.sorted().toList()) {
                String name = f.getFileName().toString();
                if (!name.matches("V(189|19[0-9])__.*\\.sql")) continue;
                String sql = Files.readAllLines(f).stream().filter(l -> !l.trim().startsWith("--")).collect(Collectors.joining("\n"));
                Matcher mt = pair.matcher(sql);
                while (mt.find()) {
                    // V207 took the infrastructure permissions back from everyone the old grants gave them to, so no legacy name may open them here
                    if (!RETIRED.contains(mt.group(1)) && !com.kaknnea.pos.security.InfrastructurePermissions.contains(mt.group(2))) {
                        m.computeIfAbsent(mt.group(1), k -> new TreeSet<>()).add(mt.group(2));
                    }
                }
            }
        } catch (IOException e) {
            throw new IllegalStateException("cannot read the migrations", e);
        }
        return m;
    }

    /** What a holder of the given PERM_ names (without prefix) is granted: the closure of the migrations' pairs and their three "both together" rules. */
    public static Set<String> granted(Set<String> held) {
        Set<String> out = new TreeSet<>(held);
        boolean changed = true;
        while (changed) {
            changed = false;
            for (String h : new TreeSet<>(out)) {
                for (String n : MAP.getOrDefault(h, Set.of())) changed |= out.add(n);
            }
            if (out.contains("COST_VIEW") && (out.contains("INVENTORY_MANAGE") || out.contains("REPORTS_VIEW"))) changed |= out.add("INV_VALUATION_VIEW");
            if (out.contains("REPORTS_VIEW") && out.contains("COST_VIEW")) {
                changed |= out.add("REPORTS_PROFIT_VIEW");
                changed |= out.add("REPORTS_PROFIT_EXPORT");
            }
            if (out.contains("USERS_MANAGE") && out.contains("ROLE_MANAGE")) changed |= out.add("USERS_ROLE_ASSIGN");
        }
        return out;
    }

    /** The authorities plus, for every PERM_ legacy name among them, what the migrations granted. A principal with {@link #NO_EXPANSION} comes back unchanged. */
    public static Set<GrantedAuthority> expand(java.util.Collection<? extends GrantedAuthority> authorities) {
        Set<GrantedAuthority> out = new LinkedHashSet<>(authorities);
        if (authorities.stream().anyMatch(a -> a.getAuthority().endsWith(NO_EXPANSION))) return out;
        Set<String> held = authorities.stream().map(GrantedAuthority::getAuthority).filter(a -> a.startsWith("PERM_")).map(a -> a.substring(5))
                .collect(Collectors.toCollection(TreeSet::new));
        for (String g : granted(held)) {
            if (!held.contains(g)) out.add(new SimpleGrantedAuthority("PERM_" + g));
        }
        return out;
    }

    public static String[] expand(String... authorities) {
        List<GrantedAuthority> in = java.util.Arrays.stream(authorities).<GrantedAuthority>map(SimpleGrantedAuthority::new).toList();
        return expand(in).stream().map(GrantedAuthority::getAuthority).toArray(String[]::new);
    }
}
