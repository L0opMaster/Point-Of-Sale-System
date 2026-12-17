package com.kaknnea.pos.testsupport;

import java.lang.annotation.ElementType;
import java.lang.annotation.Retention;
import java.lang.annotation.RetentionPolicy;
import java.lang.annotation.Target;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.context.TestContext;
import org.springframework.test.context.TestExecutionListeners;
import org.springframework.test.context.support.AbstractTestExecutionListener;
import org.springframework.test.context.transaction.TestTransaction;

/**
 * Runs the test with {@code security.enforcement_mode = AUDIT}. The migrated database starts in ENFORCE (V200), and policy
 * violations are then refused instead of logged.
 *
 * <p>For tests whose subject is something other than the policy - tax, report costs, document numbers, a sale's life cycle - that were
 * written when AUDIT was the seeded default, and whose users and stores are not set up to pass the policy checks. A test that is ABOUT the
 * policy must not use this: it sets the mode it needs itself (see {@code ApprovalAndPolicyIntegrationTest}).
 *
 * <p>Only for a {@code @Transactional} test class: the update is made inside the test's transaction and rolls back with it, so the mode
 * never leaks into another class. Without a transaction the listener fails the test rather than commit AUDIT to the shared database.
 */
@Retention(RetentionPolicy.RUNTIME)
@Target(ElementType.TYPE)
@TestExecutionListeners(listeners = LegacyAuditMode.Listener.class, mergeMode = TestExecutionListeners.MergeMode.MERGE_WITH_DEFAULTS)
public @interface LegacyAuditMode {

    /** Runs after the transactional listener (order 4000) has opened the test's transaction, before the {@code @BeforeEach} methods. */
    class Listener extends AbstractTestExecutionListener {

        @Override
        public int getOrder() {
            return 4500;
        }

        @Override
        public void beforeTestMethod(TestContext testContext) {
            if (!TestTransaction.isActive()) {
                throw new IllegalStateException("@LegacyAuditMode needs a @Transactional test class: the AUDIT setting must roll back with the test");
            }
            testContext.getApplicationContext().getBean(JdbcTemplate.class)
                    .update("update system_settings set setting_value = 'AUDIT' where setting_key = 'security.enforcement_mode'");
        }
    }
}
