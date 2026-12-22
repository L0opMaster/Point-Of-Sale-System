package com.kaknnea.pos.security;

import static org.junit.jupiter.api.Assertions.*;

import jakarta.servlet.FilterChain;
import org.junit.jupiter.api.Test;
import org.springframework.mock.web.MockHttpServletRequest;
import org.springframework.mock.web.MockHttpServletResponse;

class CachingAndRateLimitTest {

    @Test
    void rateLimitFilterEnforcesLimitAndReturns429WithRetryAfter() throws Exception {
        RateLimitProperties props = new RateLimitProperties();
        props.setEnabled(true);
        props.setAuthPerMinute(3);
        props.setTrustProxyHeaders(false);

        RateLimitFilter filter = new RateLimitFilter(props);
        FilterChain noopChain = (req, res) -> {};

        for (int i = 0; i < 3; i++) {
            MockHttpServletRequest req = new MockHttpServletRequest("POST", "/api/auth/login");
            req.setRemoteAddr("10.0.0.5");
            MockHttpServletResponse res = new MockHttpServletResponse();
            filter.doFilter(req, res, noopChain);
            assertEquals(200, res.getStatus(), "Request " + (i + 1) + " should pass");
            assertEquals("3", res.getHeader("X-RateLimit-Limit"));
        }

        // 4th request exceeds burst limit of 3 -> 429 Too Many Requests
        MockHttpServletRequest blockedReq = new MockHttpServletRequest("POST", "/api/auth/login");
        blockedReq.setRemoteAddr("10.0.0.5");
        MockHttpServletResponse blockedRes = new MockHttpServletResponse();
        filter.doFilter(blockedReq, blockedRes, noopChain);

        assertEquals(429, blockedRes.getStatus());
        assertNotNull(blockedRes.getHeader("Retry-After"));
        assertTrue(blockedRes.getContentAsString().contains("RATE_LIMIT_EXCEEDED"));
    }

    @Test
    void rateLimitIgnoresSpoofedForwardedHeaderWhenTrustProxyIsFalse() {
        RateLimitProperties props = new RateLimitProperties();
        props.setTrustProxyHeaders(false);
        RateLimitFilter filter = new RateLimitFilter(props);

        MockHttpServletRequest req = new MockHttpServletRequest("POST", "/api/auth/login");
        req.setRemoteAddr("192.168.1.50");
        req.addHeader("X-Forwarded-For", "1.2.3.4");
        assertEquals("192.168.1.50", filter.resolveClientKey(req));

        props.setTrustProxyHeaders(true);
        assertEquals("1.2.3.4", filter.resolveClientKey(req));
    }

    @Test
    void rateLimitClassifiesTiersAccurately() {
        assertEquals(RateLimitFilter.Tier.AUTH, RateLimitFilter.classify("POST", "/api/auth/login"));
        assertEquals(RateLimitFilter.Tier.QR_WRITE, RateLimitFilter.classify("POST", "/api/public/qr/orders"));
        assertEquals(RateLimitFilter.Tier.QR_READ, RateLimitFilter.classify("GET", "/api/public/qr/products"));
        assertEquals(RateLimitFilter.Tier.REPORTS, RateLimitFilter.classify("GET", "/api/reports/sales"));
        assertEquals(RateLimitFilter.Tier.API, RateLimitFilter.classify("GET", "/api/products"));
    }

    @Test
    void resetBucketsClearsOnlyTargetIpAndTier() throws Exception {
        RateLimitProperties props = new RateLimitProperties();
        props.setEnabled(true);
        props.setAuthPerMinute(1);
        props.setApiPerMinute(1);
        RateLimitFilter filter = new RateLimitFilter(props);
        FilterChain noop = (req, res) -> {};

        // Exhaust AUTH for 10.0.0.1 and 10.0.0.2
        for (String ip : new String[]{"10.0.0.1", "10.0.0.2"}) {
            MockHttpServletRequest r = new MockHttpServletRequest("POST", "/api/auth/login");
            r.setRemoteAddr(ip);
            filter.doFilter(r, new MockHttpServletResponse(), noop);
        }
        // Reset only 10.0.0.1 AUTH -> 10.0.0.1 passes, 10.0.0.2 stays 429
        assertEquals(1, filter.resetBuckets("10.0.0.1", "AUTH"));

        MockHttpServletRequest r1 = new MockHttpServletRequest("POST", "/api/auth/login");
        r1.setRemoteAddr("10.0.0.1");
        MockHttpServletResponse res1 = new MockHttpServletResponse();
        filter.doFilter(r1, res1, noop);
        assertEquals(200, res1.getStatus());

        MockHttpServletRequest r2 = new MockHttpServletRequest("POST", "/api/auth/login");
        r2.setRemoteAddr("10.0.0.2");
        MockHttpServletResponse res2 = new MockHttpServletResponse();
        filter.doFilter(r2, res2, noop);
        assertEquals(429, res2.getStatus());
    }

    @Test
    void qrRateLimitIsolatesTablesBehindSharedWifiNatIp() throws Exception {
        RateLimitProperties props = new RateLimitProperties();
        props.setEnabled(true);
        props.setQrReadPerMinute(1);
        RateLimitFilter filter = new RateLimitFilter(props);
        FilterChain noop = (req, res) -> {};

        MockHttpServletRequest t1a = new MockHttpServletRequest("GET", "/api/public/qr/orders/1");
        t1a.setRemoteAddr("203.0.113.10");
        t1a.setParameter("token", "table-token-A");
        MockHttpServletResponse res1a = new MockHttpServletResponse();
        filter.doFilter(t1a, res1a, noop);
        assertEquals(200, res1a.getStatus());

        // Second request for Table A hits 429, but Table B on the same NAT IP still passes
        MockHttpServletRequest t1b = new MockHttpServletRequest("GET", "/api/public/qr/orders/1");
        t1b.setRemoteAddr("203.0.113.10");
        t1b.setParameter("token", "table-token-A");
        MockHttpServletResponse res1b = new MockHttpServletResponse();
        filter.doFilter(t1b, res1b, noop);
        assertEquals(429, res1b.getStatus());

        MockHttpServletRequest t2 = new MockHttpServletRequest("GET", "/api/public/qr/orders/2");
        t2.setRemoteAddr("203.0.113.10");
        t2.setParameter("token", "table-token-B");
        MockHttpServletResponse res2 = new MockHttpServletResponse();
        filter.doFilter(t2, res2, noop);
        assertEquals(200, res2.getStatus());

        assertEquals(2, filter.resetBuckets("203.0.113.10", "QR_READ"));
    }
}
