package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import org.junit.jupiter.api.Test;

/** No database, no Spring: the host/port guard of {@link SupplierInvoiceNumberMigrationIntegrationTest}. */
class SupplierInvoiceNumberMigrationEndpointGuardTest {

    @Test
    void unsetVariables_meanTheLoopbackHostAndTheDefaultTestPort() {
        assertEquals("127.0.0.1:3310", SupplierInvoiceNumberMigrationIntegrationTest.endpoint(null, null));
    }

    @Test
    void anExplicitLoopbackHostAndAllowedPort_isAccepted() {
        assertEquals("127.0.0.1:33950", SupplierInvoiceNumberMigrationIntegrationTest.endpoint("127.0.0.1", "33950"));
        assertEquals("127.0.0.1:33950", SupplierInvoiceNumberMigrationIntegrationTest.endpoint(null, "33950"));
    }

    @Test
    void anyOtherHost_isRefused() {
        for (String host : new String[] {"localhost", "0.0.0.0", "10.0.0.5", "db.example.com", "127.0.0.2", "::1", "", " 127.0.0.1"}) {
            assertThrows(IllegalStateException.class, () -> SupplierInvoiceNumberMigrationIntegrationTest.endpoint(host, "33950"), host);
        }
    }

    @Test
    void theDevelopmentPortAndUnusablePorts_areRefused() {
        for (String port : new String[] {"3306", "", " ", "abc", "33950x", "0", "-1", "80", "1023", "65536", "99999999999"}) {
            assertThrows(IllegalStateException.class, () -> SupplierInvoiceNumberMigrationIntegrationTest.endpoint("127.0.0.1", port), port);
        }
    }
}
