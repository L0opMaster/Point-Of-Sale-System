package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;

import jakarta.persistence.EntityManager;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.test.context.TestPropertySource;
import org.springframework.transaction.annotation.Transactional;

/** V163: the STORE_MANAGE permission exists. Since V207 only the SYSTEM_ADMIN role holds it. */
@SpringBootTest
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class StoreManagePermissionSeedIntegrationTest {

    @Autowired private EntityManager em;

    private int rolesHolding(String role) {
        return ((Number) em.createNativeQuery("select count(*) from role_permissions rp join roles r on r.id = rp.role_id "
                + "join permissions p on p.id = rp.permission_id where p.name = 'STORE_MANAGE' and r.name = ?1")
                .setParameter(1, role).getSingleResult()).intValue();
    }

    @Test
    void thePermissionExistsOnce_andOnlyTheSystemAdministratorHoldsIt() {
        assertEquals(1, ((Number) em.createNativeQuery("select count(*) from permissions where name = 'STORE_MANAGE'")
                .getSingleResult()).intValue());
        assertEquals(0, rolesHolding("OWNER"));
        assertEquals(1, rolesHolding("SYSTEM_ADMIN"));
    }

    @Test
    void aManagerAndACashierDoNotHoldIt() {
        assertEquals(0, rolesHolding("MANAGER"));
        assertEquals(0, rolesHolding("CASHIER"));
    }
}
