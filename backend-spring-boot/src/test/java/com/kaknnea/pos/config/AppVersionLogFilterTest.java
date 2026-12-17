package com.kaknnea.pos.config;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertTrue;

import ch.qos.logback.classic.Level;
import ch.qos.logback.classic.Logger;
import ch.qos.logback.classic.spi.ILoggingEvent;
import ch.qos.logback.core.read.ListAppender;
import jakarta.servlet.ServletException;
import jakarta.servlet.ServletRequest;
import jakarta.servlet.ServletResponse;
import java.io.IOException;
import java.util.concurrent.atomic.AtomicReference;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.slf4j.LoggerFactory;
import org.slf4j.MDC;
import org.springframework.mock.web.MockFilterChain;
import org.springframework.mock.web.MockHttpServletRequest;
import org.springframework.mock.web.MockHttpServletResponse;

/** The app-version filter only LOGS: it never rejects or alters a request, whatever the headers say. */
class AppVersionLogFilterTest {

    private final AppVersionLogFilter filter = new AppVersionLogFilter();
    private ListAppender<ILoggingEvent> appender;
    private Logger access;

    @BeforeEach
    void attach() {
        access = (Logger) LoggerFactory.getLogger("com.kaknnea.pos.access");
        access.setLevel(Level.INFO);
        appender = new ListAppender<>();
        appender.start();
        access.addAppender(appender);
    }

    @AfterEach
    void detach() {
        access.detachAppender(appender);
        MDC.clear();
    }

    private MockHttpServletResponse call(MockHttpServletRequest request, int status, AtomicReference<String> mdcSeen) throws Exception {
        MockHttpServletResponse response = new MockHttpServletResponse();
        filter.doFilter(request, response, new MockFilterChain() {
            @Override
            public void doFilter(ServletRequest req, ServletResponse res) throws IOException, ServletException {
                if (mdcSeen != null) {
                    mdcSeen.set(MDC.get("appName") + "|" + MDC.get("appVersion") + "|" + MDC.get("appPlatform"));
                }
                ((MockHttpServletResponse) res).setStatus(status);
                super.doFilter(req, res);
            }
        });
        return response;
    }

    @Test
    void theVersionIsLoggedAndPutInTheLoggingContext_andTheRequestIsNotChanged() throws Exception {
        MockHttpServletRequest request = new MockHttpServletRequest("POST", "/api/inventory/adjust");
        request.setQueryString("storeId=1&secret=abc");
        request.addHeader("X-App-Version", "1.1.0+2");
        request.addHeader("X-App-Name", "kaknnea-mobile");
        request.addHeader("X-App-Platform", "android");
        AtomicReference<String> seen = new AtomicReference<>();

        MockHttpServletResponse response = call(request, 200, seen);

        assertEquals(200, response.getStatus());
        assertEquals("kaknnea-mobile|1.1.0+2|android", seen.get(), "inside the request the values are in the MDC");
        assertEquals(1, appender.list.size());
        String line = appender.list.get(0).getFormattedMessage();
        assertTrue(line.contains("POST /api/inventory/adjust -> 200"), line);
        assertTrue(line.contains("version=1.1.0+2") && line.contains("app=kaknnea-mobile") && line.contains("platform=android"), line);
        assertFalse(line.contains("secret") || line.contains("storeId"), "no query string in the log: " + line);
        assertNull(MDC.get("appVersion"), "the MDC is cleaned up after the request");
    }

    @Test
    void aMissingVersionIsNotRejected_itIsLoggedAsNone() throws Exception {
        MockHttpServletResponse response = call(new MockHttpServletRequest("GET", "/api/products"), 200, null);
        assertEquals(200, response.getStatus());
        assertTrue(appender.list.get(0).getFormattedMessage().contains("version=-"), appender.list.get(0).getFormattedMessage());
    }

    @Test
    void aRefusedRequestIsLoggedToo_andItsStatusIsLeftAlone() throws Exception {
        MockHttpServletRequest request = new MockHttpServletRequest("GET", "/api/inventory/stocks");
        request.addHeader("X-App-Version", "0.9.0+1");
        assertEquals(403, call(request, 403, null).getStatus());
        assertTrue(appender.list.get(0).getFormattedMessage().contains("-> 403"));
        assertTrue(appender.list.get(0).getFormattedMessage().contains("version=0.9.0+1"));
    }

    @Test
    void aHostileHeaderCannotForgeLogLinesOrFlood() {
        assertEquals("1.1.0_ fake line", AppVersionLogFilter.clean("1.1.0\r fake line"));
        assertEquals("a_b", AppVersionLogFilter.clean("a\nb"));
        assertEquals(AppVersionLogFilter.MAX_LENGTH, AppVersionLogFilter.clean("x".repeat(500)).length());
        assertEquals("-", AppVersionLogFilter.clean("   "));
        assertEquals("-", AppVersionLogFilter.clean(null));
    }

    @Test
    void healthChecksAreNotLogged() throws Exception {
        call(new MockHttpServletRequest("GET", "/actuator/health"), 200, null);
        assertTrue(appender.list.isEmpty());
    }
}
