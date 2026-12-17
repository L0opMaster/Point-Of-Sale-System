package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;

import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.repository.RoleRepository;
import com.kaknnea.pos.repository.UserRepository;
import com.kaknnea.pos.security.JwtUtil;
import java.util.List;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.transaction.annotation.Transactional;

/**
 * Permissions are read from the DATABASE (cached), never from the token's claims. So a token issued before a role change - or a
 * token of an old release that claims permissions the user no longer has - never keeps them. Cache window set to 1 s here.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties", properties = "app.security.authority-cache-seconds=1")
class TokenPermissionsFromDatabaseIntegrationTest {

    @Autowired private MockMvc mockMvc;
    @Autowired private UserRepository userRepository;
    @Autowired private RoleRepository roleRepository;
    @Autowired private JwtUtil jwtUtil;
    @Autowired private JdbcTemplate jdbc;
    @Autowired private jakarta.persistence.EntityManager em;

    private User cashier() {
        User u = new User();
        u.setEmail("tok-" + UUID.randomUUID().toString().substring(0, 8) + "@kaknnea.test");
        u.setFullName("Tok");
        u.setPasswordHash("x");
        u.getRoles().add(roleRepository.findByName("CASHIER").orElseThrow());
        return userRepository.saveAndFlush(u);
    }

    private int status(String token, String path) throws Exception {
        return mockMvc.perform(get(path).header("Authorization", "Bearer " + token)).andReturn().getResponse().getStatus();
    }

    @Test
    void aTokenIssuedBeforeARoleChangeLosesTheRemovedPermissionWithinTheCacheWindow() throws Exception {
        User u = cashier();
        // the token claims what the cashier had at login
        String token = jwtUtil.generateToken(u.getEmail(), List.of("CASHIER"), List.of("POS_REGISTER_VIEW", "POS_REGISTER_PAY"));
        // (an endpoint only the register permissions open)
        assertEquals(200, status(token, "/api/pos/sales/pending-review-notifications"));

        // an administrator removes the register permissions from the CASHIER role (straight in the database: no cache invalidation helps)
        jdbc.update("delete rp from role_permissions rp join roles r on r.id = rp.role_id join permissions p on p.id = rp.permission_id "
                + "where r.name = 'CASHIER' and p.name in ('POS_REGISTER_VIEW', 'POS_REGISTER_SELL', 'POS_REGISTER_PAY', 'POS_REGISTER_PAY_LATER', 'POS_SALE', 'PAYMENT_PROCESS')");
        em.flush();
        Thread.sleep(1300); // longer than the 1 s cache window
        assertEquals(403, status(token, "/api/pos/sales/pending-review-notifications"));
    }

    @Test
    void aPermissionThatOnlyTheTokenClaimsIsNeverHonoured() throws Exception {
        User u = cashier();
        String token = jwtUtil.generateToken(u.getEmail(), List.of("OWNER"), List.of("ORDER_AUDIT_VIEW", "ROLE_MANAGE", "POS_REFUND"));
        assertEquals(403, status(token, "/api/pos/order-audit-log"));
        assertEquals(403, status(token, "/api/roles"));
    }

    @Test
    void aPermissionGrantedAfterLoginReachesTheOldTokenWithinTheWindow() throws Exception {
        User u = cashier();
        String token = jwtUtil.generateToken(u.getEmail(), List.of("CASHIER"), List.of("POS_SALE"));
        assertEquals(403, status(token, "/api/pos/order-audit-log"));
        jdbc.update("insert into role_permissions (role_id, permission_id) select r.id, p.id from roles r, permissions p "
                + "where r.name = 'CASHIER' and p.name = 'ORDER_AUDIT_VIEW'");
        em.flush();
        Thread.sleep(1300);
        assertEquals(200, status(token, "/api/pos/order-audit-log"));
    }
}
