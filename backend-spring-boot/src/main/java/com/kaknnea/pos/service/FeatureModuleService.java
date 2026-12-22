package com.kaknnea.pos.service;

import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.security.AuthorityService;
import com.kaknnea.pos.util.SecurityUtil;
import java.time.Instant;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

/**
 * Vendor-controlled licensed feature modules ({@code company_feature_modules}, V211).
 *
 * <p>Enforces hard parent-child dependency cascades so toggling modules can never create a
 * "locked door" (e.g. PURCHASING requires INVENTORY; QR_MENU requires DINING_WAITER).
 *
 * <p>Permission filtering runs inside {@link AuthorityService#snapshot(String)} for all non-SUPER_ADMIN
 * users (including OWNER and client SYSTEM_ADMIN), so turning a module OFF hides it across every
 * frontend app and blocks its backend endpoints with 403 immediately.
 */
@Service
public class FeatureModuleService {

    public static final String INVENTORY = "INVENTORY";
    public static final String PURCHASING = "PURCHASING";
    public static final String FINANCE = "FINANCE";
    public static final String CUSTOMERS_LOYALTY = "CUSTOMERS_LOYALTY";
    public static final String HR_EMPLOYEES = "HR_EMPLOYEES";
    public static final String KITCHEN_DISPLAY = "KITCHEN_DISPLAY";
    public static final String DINING_WAITER = "DINING_WAITER";
    public static final String QR_MENU = "QR_MENU";
    public static final String SELF_SERVICE_TERMINALS = "SELF_SERVICE_TERMINALS";
    public static final String SELF_SERVICE_BRANCHES = "SELF_SERVICE_BRANCHES";
    public static final String AUDIT_LOGS = "AUDIT_LOGS";

    /** Hard parent dependencies: enabling key auto-enables value; disabling value auto-disables key. */
    public static final Map<String, String> REQUIRES_PARENT = Map.of(
            PURCHASING, INVENTORY,
            QR_MENU, DINING_WAITER,
            SELF_SERVICE_BRANCHES, SELF_SERVICE_TERMINALS
    );

    public record ModuleSpec(String key, String displayName, String category, boolean defaultEnabled, String requires) {}

    public static final List<ModuleSpec> CATALOG = List.of(
            new ModuleSpec(INVENTORY, "Inventory Management", "BUSINESS", true, null),
            new ModuleSpec(PURCHASING, "Purchasing & Suppliers", "BUSINESS", true, INVENTORY),
            new ModuleSpec(FINANCE, "Finance & Profit Reports", "BUSINESS", true, null),
            new ModuleSpec(CUSTOMERS_LOYALTY, "Customers, Credit & Loyalty", "BUSINESS", true, null),
            new ModuleSpec(HR_EMPLOYEES, "HR & Employees", "BUSINESS", true, null),
            new ModuleSpec(KITCHEN_DISPLAY, "Kitchen / Bar Display (KDS)", "COMPANION", true, null),
            new ModuleSpec(DINING_WAITER, "Dining Tables, Reservations & Waiter", "COMPANION", true, null),
            new ModuleSpec(QR_MENU, "Customer QR Self-Order Menu", "COMPANION", true, DINING_WAITER),
            new ModuleSpec(SELF_SERVICE_TERMINALS, "Allow Client Terminal Management", "SCALING", false, null),
            new ModuleSpec(SELF_SERVICE_BRANCHES, "Allow Client Branch Management", "SCALING", false, SELF_SERVICE_TERMINALS),
            new ModuleSpec(AUDIT_LOGS, "Activity & Security Audit Logs", "BUSINESS", false, null)
    );

    public record ModuleState(
            String moduleKey,
            String displayName,
            String category,
            boolean enabled,
            String requires,
            List<String> requiredBy,
            String updatedAt,
            String updatedBy
    ) {}

    private final JdbcTemplate jdbc;
    private final AuthorityService authorityService;
    private volatile Map<String, Boolean> cache;

    @org.springframework.beans.factory.annotation.Autowired(required = false)
    @org.springframework.context.annotation.Lazy
    private AuditService auditService;

    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private com.kaknnea.pos.repository.UserRepository userRepository;

    public FeatureModuleService(JdbcTemplate jdbc, AuthorityService authorityService) {
        this.jdbc = jdbc;
        this.authorityService = authorityService;
    }

    /** Loads module enabled flags (cached in memory; invalidated on every write). */
    public Map<String, Boolean> enabledMap() {
        Map<String, Boolean> current = cache;
        if (current != null) {
            return current;
        }
        Map<String, Boolean> loaded = new ConcurrentHashMap<>();
        for (ModuleSpec spec : CATALOG) {
            loaded.put(spec.key(), spec.defaultEnabled());
        }
        try {
            jdbc.query("select module_key, enabled from company_feature_modules", rs -> {
                loaded.put(rs.getString(1).toUpperCase(Locale.ROOT), rs.getBoolean(2));
            });
            cache = loaded;
        } catch (Exception ignored) {
            // Table may not exist in minimal unit-test schemas; return defaults without poisoning cache.
        }
        return loaded;
    }

    public void invalidateCache() {
        cache = null;
    }

    public boolean isEnabled(String moduleKey) {
        if (moduleKey == null) {
            return true;
        }
        Boolean val = enabledMap().get(moduleKey.toUpperCase(Locale.ROOT));
        return val == null || val;
    }

    /** Returns the sorted list of currently enabled module keys (delivered to clients in /api/auth/login and /api/auth/me). */
    public List<String> enabledModuleKeys() {
        return enabledMap().entrySet().stream()
                .filter(e -> Boolean.TRUE.equals(e.getValue()))
                .map(Map.Entry::getKey)
                .sorted()
                .toList();
    }

    /**
     * Maps a bare permission name (without {@code PERM_}) to the business/companion module that owns it,
     * or {@code null} when it belongs to Always-ON Core POS / Shifts / Catalog / Basic Sales / Settings.
     */
    public static String moduleForPermission(String rawPermission) {
        if (rawPermission == null || rawPermission.isBlank()) {
            return null;
        }
        String p = rawPermission.startsWith("PERM_") ? rawPermission.substring(5) : rawPermission;
        // Purchasing (subset of INV_* — checked BEFORE generic INV_)
        if (p.startsWith("INV_PURCHASES_") || p.startsWith("INV_SUPPLIERS_")
                || p.startsWith("INV_DAILY_PURCHASE_") || p.equals("PURCHASE_MANAGE")) {
            return PURCHASING;
        }
        // Inventory
        if (p.startsWith("INV_") || p.equals("INVENTORY_MANAGE")
                || p.equals("REPORTS_INVENTORY_VIEW") || p.equals("REPORTS_INVENTORY_EXPORT")) {
            return INVENTORY;
        }
        // Finance & Profit Reports
        if (p.startsWith("FINANCE_") || p.startsWith("EXPENSE_")
                || p.equals("COST_VIEW")
                || p.equals("REPORTS_FINANCE_VIEW") || p.equals("REPORTS_PROFIT_VIEW")
                || p.equals("REPORTS_PROFIT_EXPORT") || p.equals("OWNER_REPORT_VIEW")) {
            return FINANCE;
        }
        // Customers, Credit & Loyalty (Pay Later requires a customer!)
        if (p.startsWith("CUSTOMERS_") || p.startsWith("CUSTOMER_")
                || p.equals("LOYALTY_MANAGE") || p.equals("POS_REGISTER_PAY_LATER")
                || p.equals("POS_RECURRING_INVOICE_MANAGE")) {
            return CUSTOMERS_LOYALTY;
        }
        // HR & Employees (decoupled from USERS_* / ROLES_*)
        if (p.startsWith("HR_") || p.startsWith("PAYROLL_")
                || p.equals("EMPLOYEE_VIEW") || p.equals("EMPLOYEE_MANAGE")) {
            return HR_EMPLOYEES;
        }
        // Kitchen Display (keep DINING_KITCHEN_SEND under DINING_WAITER so QR/Waiter acceptance still works)
        if (p.equals("DINING_KITCHEN_OPERATE") || p.equals("KITCHEN_OPERATE")
                || p.equals("DINING_KITCHEN_VIEW") || p.equals("DINING_KITCHEN_CANCEL")
                || p.equals("DINING_KITCHEN_DELIVER")) {
            return KITCHEN_DISPLAY;
        }
        // QR Menu tokens
        if (p.equals("DINING_TABLES_QR") || p.equals("DINING_TABLES_QR_REGENERATE")) {
            return QR_MENU;
        }
        // Dining Tables, Reservations, Held Tickets & Waiter
        if (p.startsWith("DINING_") || p.startsWith("RESERVATION_")
                || p.equals("TABLE_MANAGE") || p.equals("HELD_TICKET_RELEASE")
                || p.equals("POS_PREDEFINED_TICKETS_MANAGE")) {
            return DINING_WAITER;
        }
        // Self-Service Terminal & Device Management (vendor-controlled, default OFF)
        if (p.equals("DEVICE_TERMINATE") || p.equals("DEVICE_TERMINATE_ALL") || p.equals("DEVICE_SELF_REGISTER")) {
            return SELF_SERVICE_TERMINALS;
        }
        // Activity & Security Audit Logs (vendor-controlled)
        if (p.equals("AUDIT_LOGS_VIEW") || p.startsWith("AUDIT_LOGS_") || p.equals("REPORTS_AUDIT_VIEW")) {
            return AUDIT_LOGS;
        }
        return null;
    }

    /** True when the permission is allowed for non-SUPER_ADMIN users under the current module switches. */
    public boolean isPermissionAllowed(String permissionName) {
        String module = moduleForPermission(permissionName);
        return module == null || isEnabled(module);
    }

    /** Enforces that a licensed module is enabled for non-SUPER_ADMIN callers (prevents shared Core authority bypasses). */
    public void requireEnabled(String moduleKey) {
        if (!com.kaknnea.pos.util.RoleUtil.hasRole(com.kaknnea.pos.security.RoleConstants.SUPER_ADMIN)
                && !isEnabled(moduleKey)) {
            throw new org.springframework.security.access.AccessDeniedException("Feature module " + moduleKey + " is not enabled");
        }
    }

    /** Extra infrastructure permissions granted to OWNER & client SYSTEM_ADMIN when self-service toggles are ON. */
    public Set<String> selfServicePermissions() {
        java.util.LinkedHashSet<String> extra = new java.util.LinkedHashSet<>();
        if (isEnabled(SELF_SERVICE_TERMINALS)) {
            extra.add("SHIFTS_REGISTERS_VIEW");
            extra.add("SHIFTS_REGISTERS_MANAGE");
            extra.add("SHIFTS_REGISTERS_BIND_DEVICE");
            extra.add("DEVICE_TERMINATE");
            extra.add("DEVICE_TERMINATE_ALL");
        }
        if (isEnabled(SELF_SERVICE_BRANCHES)) {
            extra.add("STORE_MANAGE");
        }
        return extra;
    }

    @Transactional(readOnly = true)
    public List<ModuleState> listAll() {
        Map<String, Map<String, Object>> dbRows = new LinkedHashMap<>();
        try {
            for (Map<String, Object> row : jdbc.queryForList(
                    "select module_key, display_name, category, enabled, updated_at, updated_by from company_feature_modules")) {
                Object key = row.get("module_key");
                if (key != null) {
                    dbRows.put(key.toString().toUpperCase(Locale.ROOT), row);
                }
            }
        } catch (Exception ignored) {
            // fallback to catalog defaults
        }
        List<ModuleState> out = new ArrayList<>();
        for (ModuleSpec spec : CATALOG) {
            Map<String, Object> r = dbRows.get(spec.key());
            boolean enabled = r != null && r.get("enabled") instanceof Boolean b ? b
                    : (r != null && r.get("enabled") instanceof Number n ? n.intValue() != 0 : spec.defaultEnabled());
            String updatedAt = r != null && r.get("updated_at") != null ? r.get("updated_at").toString() : null;
            String updatedBy = r != null && r.get("updated_by") != null ? r.get("updated_by").toString() : null;
            List<String> children = REQUIRES_PARENT.entrySet().stream()
                    .filter(e -> spec.key().equals(e.getValue()))
                    .map(Map.Entry::getKey)
                    .toList();
            out.add(new ModuleState(spec.key(), spec.displayName(), spec.category(), enabled, spec.requires(), children, updatedAt, updatedBy));
        }
        return out;
    }

    /**
     * Updates a module's enabled flag with hard dependency cascades:
     * <ul>
     *   <li>Enabling a child module automatically enables its required parent module.</li>
     *   <li>Disabling a parent module automatically disables all dependent child modules.</li>
     * </ul>
     */
    @org.springframework.cache.annotation.CacheEvict(
            cacheNames = {
                com.kaknnea.pos.config.CacheConfig.QR_PUBLIC_CATEGORIES,
                com.kaknnea.pos.config.CacheConfig.QR_PUBLIC_MENU
            },
            allEntries = true)
    @Transactional
    public List<ModuleState> setEnabled(String rawKey, boolean enabled) {
        String key = rawKey == null ? "" : rawKey.trim().toUpperCase(Locale.ROOT);
        ModuleSpec spec = CATALOG.stream().filter(s -> s.key().equals(key)).findFirst()
                .orElseThrow(() -> new ApiException("Unknown feature module: " + rawKey));
        String actor = SecurityUtil.currentUsername();
        Instant now = Instant.now();

        List<String> toUpdate = new ArrayList<>();
        toUpdate.add(spec.key());
        if (enabled) {
            // Enable required parent first (e.g. PURCHASING -> INVENTORY, QR_MENU -> DINING_WAITER)
            String parent = REQUIRES_PARENT.get(spec.key());
            if (parent != null) {
                toUpdate.add(parent);
            }
        } else {
            // Disable dependent children (e.g. INVENTORY -> PURCHASING, DINING_WAITER -> QR_MENU)
            for (Map.Entry<String, String> entry : REQUIRES_PARENT.entrySet()) {
                if (spec.key().equals(entry.getValue())) {
                    toUpdate.add(entry.getKey());
                }
            }
        }

        for (String targetKey : toUpdate) {
            ModuleSpec targetSpec = CATALOG.stream().filter(s -> s.key().equals(targetKey)).findFirst().orElseThrow();
            boolean wasEnabled = isEnabled(targetKey);
            java.sql.Timestamp tsNow = java.sql.Timestamp.from(now);
            int updated;
            if (enabled) {
                if (!wasEnabled) {
                    updated = jdbc.update(
                            "update company_feature_modules set enabled = ?, enabled_since = ?, updated_at = ?, updated_by = ? where module_key = ?",
                            true, tsNow, tsNow, actor, targetKey);
                } else {
                    updated = jdbc.update(
                            "update company_feature_modules set enabled = ?, updated_at = ?, updated_by = ? where module_key = ?",
                            true, tsNow, actor, targetKey);
                }
            } else {
                updated = jdbc.update(
                        "update company_feature_modules set enabled = ?, enabled_since = NULL, updated_at = ?, updated_by = ? where module_key = ?",
                        false, tsNow, actor, targetKey);
            }
            if (updated == 0) {
                jdbc.update(
                        "insert into company_feature_modules (module_key, display_name, category, enabled, enabled_since, updated_at, updated_by) values (?,?,?,?,?,?,?)",
                        targetSpec.key(), targetSpec.displayName(), targetSpec.category(), enabled, enabled ? tsNow : null, tsNow, actor);
            }
            if (auditService != null && wasEnabled != enabled) {
                com.kaknnea.pos.domain.User actorUser = (userRepository != null && actor != null)
                        ? userRepository.findByEmail(actor).orElse(null)
                        : null;
                auditService.logPlatform(
                        actorUser,
                        "PLATFORM_MODULE_UPDATED",
                        "CompanyFeatureModule",
                        targetKey,
                        Map.of("enabled", wasEnabled),
                        Map.of("enabled", enabled));
            }
        }

        invalidateCache();
        authorityService.invalidateAll();
        return listAll();
    }

    /** Returns the timestamp when a module was enabled for the client (Option C cutoff for AUDIT_LOGS), or null if unset. */
    public Instant enabledSince(String moduleKey) {
        if (moduleKey == null) return null;
        try {
            List<java.sql.Timestamp> rows = jdbc.queryForList(
                    "select enabled_since from company_feature_modules where module_key = ?",
                    java.sql.Timestamp.class, moduleKey.toUpperCase(Locale.ROOT));
            if (!rows.isEmpty() && rows.get(0) != null) {
                return rows.get(0).toInstant();
            }
        } catch (Exception ignored) {
            // minimal unit-test schema
        }
        return null;
    }
}
