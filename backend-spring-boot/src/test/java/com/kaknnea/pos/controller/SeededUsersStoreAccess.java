package com.kaknnea.pos.controller;

import org.junit.jupiter.api.extension.BeforeEachCallback;
import org.junit.jupiter.api.extension.BeforeTestExecutionCallback;
import org.junit.jupiter.api.extension.ExtensionContext;
import org.springframework.context.ApplicationContext;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.context.junit.jupiter.SpringExtension;
import org.springframework.test.context.transaction.TestTransaction;

/**
 * Test support for classes that are about shifts, sales or reports - not about store authorization.
 *
 * <p>Opening a shift from an unbound client that names a store or a register now needs an ACTIVE
 * {@code user_stores} membership (P2C-3C). These tests open shifts as the seeded {@code *@kaknnea.local} users, so
 * just before each test method (after its {@code @BeforeEach} has created its stores and registers) this extension
 * grants those seeded users every store that exists (stores, registers and users have IDENTITY ids, so they are
 * already inserted and visible to this statement inside the same transaction). It only runs inside the test's own transaction, so the grants
 * are rolled back with it and never leak into another test.
 *
 * <p>Tests that exercise the authorization itself ({@link UserStoreMembershipIntegrationTest},
 * {@link ShiftOpenStoreAuthorizationIntegrationTest}) must NOT use this extension.
 */
public class SeededUsersStoreAccess implements BeforeEachCallback, BeforeTestExecutionCallback {

    @Override
    public void beforeEach(ExtensionContext context) {
        current = SpringExtension.getApplicationContext(context);
    }

    @Override
    public void beforeTestExecution(ExtensionContext context) {
        if (!TestTransaction.isActive()) {
            throw new IllegalStateException("SeededUsersStoreAccess is for @Transactional tests only; grant memberships explicitly in a test that commits");
        }
        grantAll(SpringExtension.getApplicationContext(context));
    }

    private static volatile ApplicationContext current;

    /**
     * For a test whose helper creates a store or register INSIDE the test body, after this extension has run: call it
     * right before opening the shift. Uses the context of the test that is running.
     */
    static void grantAll() {
        grantAll(current);
    }

    /** Also callable from a test body that creates a store after the extension has run. */
    static void grantAll(ApplicationContext app) {
        app.getBean(JdbcTemplate.class).update(
                "insert into user_stores (user_id, store_id, active, created_at) "
                        + "select u.id, s.id, 1, current_timestamp from users u cross join stores s "
                        + "where u.email like '%@kaknnea.local' "
                        + "and not exists (select 1 from user_stores us where us.user_id = u.id and us.store_id = s.id)");
    }

    /**
     * For a test that COMMITS its data (so the extension above cannot be used): grants the seeded users {@code storeId},
     * and {@link #revokeCommitted} must run first in that test's cleanup, before it deletes registers or stores.
     */
    static void grantCommitted(JdbcTemplate jdbc, long storeId) {
        jdbc.update("insert into user_stores (user_id, store_id, active, created_at) "
                + "select u.id, ?, 1, current_timestamp from users u where u.email like '%@kaknnea.local' "
                + "and not exists (select 1 from user_stores us where us.user_id = u.id and us.store_id = ?)", storeId, storeId);
    }

    static void revokeCommitted(JdbcTemplate jdbc) {
        jdbc.update("delete from user_stores where user_id in (select id from users where email like '%@kaknnea.local')");
    }
}
