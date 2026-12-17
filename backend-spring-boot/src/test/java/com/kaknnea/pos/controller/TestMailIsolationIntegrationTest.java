package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.mail.javamail.JavaMailSender;
import org.springframework.mail.javamail.JavaMailSenderImpl;
import org.springframework.test.context.TestPropertySource;

/**
 * Guards the test configuration: a test context must never be able to reach a real mail server. The application default
 * mail host is a public SMTP service; the test properties replace it with a closed loopback port, so a test that forgets
 * to mock {@code EmailService} fails locally instead of connecting out (or, with real credentials in the environment,
 * delivering an email).
 */
@SpringBootTest
@TestPropertySource(locations = "classpath:application-test.properties")
class TestMailIsolationIntegrationTest {

    @Autowired
    private JavaMailSender mailSender;

    @Test
    void testContextsOnlyKnowALoopbackMailHostAndNoCredentials() {
        JavaMailSenderImpl impl = (JavaMailSenderImpl) mailSender;
        assertEquals("127.0.0.1", impl.getHost(), "test contexts must not use a real mail host");
        assertEquals(1, impl.getPort(),
                "the test mail port must be the closed loopback port");
        assertTrue(impl.getUsername() == null || impl.getUsername().isBlank(), "no mail credentials in test contexts");
        assertTrue(impl.getPassword() == null || impl.getPassword().isBlank(), "no mail credentials in test contexts");
    }
}
