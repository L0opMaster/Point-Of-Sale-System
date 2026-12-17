package com.kaknnea.pos.security;

import jakarta.servlet.FilterChain;
import org.junit.jupiter.api.Test;
import org.springframework.mock.web.MockHttpServletRequest;
import org.springframework.mock.web.MockHttpServletResponse;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.verify;

class MediaSecurityHeaderFilterTest {

    @Test
    void addsNoSniffAndSandboxCspHeadersToMediaResponses() throws Exception {
        MediaSecurityHeaderFilter filter = new MediaSecurityHeaderFilter();
        MockHttpServletRequest req = new MockHttpServletRequest("GET", "/media/images/sample.png");
        MockHttpServletResponse res = new MockHttpServletResponse();
        FilterChain chain = mock(FilterChain.class);

        filter.doFilter(req, res, chain);

        assertEquals("nosniff", res.getHeader("X-Content-Type-Options"));
        assertEquals("default-src 'none'; sandbox", res.getHeader("Content-Security-Policy"));
        verify(chain).doFilter(req, res);
    }

    @Test
    void doesNotModifyNonMediaResponses() throws Exception {
        MediaSecurityHeaderFilter filter = new MediaSecurityHeaderFilter();
        MockHttpServletRequest req = new MockHttpServletRequest("GET", "/api/stores");
        MockHttpServletResponse res = new MockHttpServletResponse();
        FilterChain chain = mock(FilterChain.class);

        filter.doFilter(req, res, chain);

        assertNull(res.getHeader("Content-Security-Policy"));
        verify(chain).doFilter(req, res);
    }
}
