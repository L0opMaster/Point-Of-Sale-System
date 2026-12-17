package com.kaknnea.pos.service;

import java.util.List;

/**
 * The Employees, Users and Roles rules that are decided in code (a field of a response or a payload, the all-stores scope), not in a
 * {@code @PreAuthorize}: the granular permission (V198). A caller qualifies with ANY name in a list. Names are stored without the {@code PERM_} prefix; the controllers' guards list
 * the same names (annotations need literals). The OWNER role holds all of them.
 */
public final class HrPermissions {
    private HrPermissions() {}

    /** Seeing an employee's salary (and the payroll figures derived from it). */
    public static final List<String> SALARY_VIEW = List.of("HR_EMPLOYEES_SALARY_VIEW");

    /** Which stores a user belongs to: changing it is Top Management's (this permission AND the all-stores scope). */
    public static final List<String> USERS_STORES_MANAGE = List.of("USERS_STORES_MANAGE");

    /** Editing a role template, shared by every store: Top Management's (this permission AND the all-stores scope). */
    public static final List<String> ROLES_PERMISSIONS_EDIT = List.of("ROLES_PERMISSIONS_EDIT");

    /** Giving a role every permission. */
    public static final List<String> ROLES_GRANT_ALL = List.of("ROLES_GRANT_ALL");

    /** Creating a role template (V204): Top Management's (this permission AND the all-stores scope). */
    public static final List<String> ROLES_CREATE = List.of("ROLES_CREATE");
}
