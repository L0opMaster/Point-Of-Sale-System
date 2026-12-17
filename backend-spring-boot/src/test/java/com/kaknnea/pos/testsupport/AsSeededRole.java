package com.kaknnea.pos.testsupport;

import java.lang.annotation.ElementType;
import java.lang.annotation.Retention;
import java.lang.annotation.RetentionPolicy;
import java.lang.annotation.Target;
import org.springframework.security.test.context.support.WithSecurityContext;

/**
 * Runs the test as a user holding exactly what the SEEDED role holds in the migrated test database: ROLE_x and one PERM_ per
 * granted permission (the OWNER role holds all of them). Replaces {@code @WithMockUser(roles = "CASHIER")}: since the roles
 * release a role NAME opens nothing by itself, so a test that wants "a cashier" must carry the cashier's real permissions.
 */
@Retention(RetentionPolicy.RUNTIME)
@Target({ElementType.TYPE, ElementType.METHOD})
@WithSecurityContext(factory = SeededRoleSecurityContextFactory.class)
public @interface AsSeededRole {
    String value();

    String username() default "";
}
