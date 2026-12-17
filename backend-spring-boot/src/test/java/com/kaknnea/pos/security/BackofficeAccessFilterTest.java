package com.kaknnea.pos.security;

import com.kaknnea.pos.repository.DeviceRepository;
import jakarta.servlet.FilterChain;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.mock.web.MockHttpServletRequest;
import org.springframework.mock.web.MockHttpServletResponse;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.test.util.ReflectionTestUtils;

import java.util.List;
import java.util.Optional;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.mockito.Mockito.*;

@ExtendWith(MockitoExtension.class)
class BackofficeAccessFilterTest {

    @Mock
    private DeviceRepository deviceRepository;

    @AfterEach
    void clearSecurity() {
        SecurityContextHolder.clearContext();
    }

    private void authenticateWith(String... authorities) {
        var auths = java.util.Arrays.stream(authorities).map(SimpleGrantedAuthority::new).toList();
        SecurityContextHolder.getContext().setAuthentication(
                new UsernamePasswordAuthenticationToken("staff@kaknnea.local", "n/a", auths));
    }

    private DeviceContextFilter strictFilter() {
        DeviceContextFilter filter = new DeviceContextFilter(deviceRepository);
        ReflectionTestUtils.setField(filter, "requireDevicePlacement", true);
        return filter;
    }

    @Test
    void backofficeStaffCanAccessBackofficeEndpointsOnUnboundDevice() throws Exception {
        authenticateWith(AuthConstants.PERM_BACKOFFICE_ACCESS, "PERM_REPORTS_SALES_VIEW");
        when(deviceRepository.findByTerminalId("UNBOUND-LAPTOP")).thenReturn(Optional.empty());

        DeviceContextFilter filter = strictFilter();
        MockHttpServletRequest req = new MockHttpServletRequest("GET", "/api/reports/sales");
        req.addHeader(DeviceContextFilter.TERMINAL_HEADER, "UNBOUND-LAPTOP");
        MockHttpServletResponse res = new MockHttpServletResponse();
        FilterChain chain = mock(FilterChain.class);

        filter.doFilter(req, res, chain);

        assertEquals(200, res.getStatus());
        verify(chain).doFilter(req, res);
    }

    @Test
    void backofficeStaffIsStillBlockedOnTillEndpointsWithoutBoundDevice() throws Exception {
        authenticateWith(AuthConstants.PERM_BACKOFFICE_ACCESS, "PERM_POS_REGISTER_SELL");
        when(deviceRepository.findByTerminalId("UNBOUND-LAPTOP")).thenReturn(Optional.empty());

        DeviceContextFilter filter = strictFilter();
        MockHttpServletRequest req = new MockHttpServletRequest("POST", "/api/sales");
        req.addHeader(DeviceContextFilter.TERMINAL_HEADER, "UNBOUND-LAPTOP");
        MockHttpServletResponse res = new MockHttpServletResponse();
        FilterChain chain = mock(FilterChain.class);

        filter.doFilter(req, res, chain);

        assertEquals(403, res.getStatus());
        verify(chain, never()).doFilter(req, res);
    }

    @Test
    void storeStaffWithoutBackofficeAccessIsBlockedOnUnboundDevice() throws Exception {
        authenticateWith("PERM_POS_REGISTER_SELL");
        when(deviceRepository.findByTerminalId("UNBOUND-POS")).thenReturn(Optional.empty());

        DeviceContextFilter filter = strictFilter();
        MockHttpServletRequest req = new MockHttpServletRequest("GET", "/api/reports/sales");
        req.addHeader(DeviceContextFilter.TERMINAL_HEADER, "UNBOUND-POS");
        MockHttpServletResponse res = new MockHttpServletResponse();
        FilterChain chain = mock(FilterChain.class);

        filter.doFilter(req, res, chain);

        assertEquals(403, res.getStatus());
        verify(chain, never()).doFilter(req, res);
    }

    @Test
    void storeStaffCanUseUnboundDeviceWhenFlexiblePlacementEnabled() throws Exception {
        authenticateWith("PERM_POS_REGISTER_SELL");
        when(deviceRepository.findByTerminalId("FLEX-POS")).thenReturn(Optional.empty());

        DeviceContextFilter filter = new DeviceContextFilter(deviceRepository);
        MockHttpServletRequest req = new MockHttpServletRequest("GET", "/api/reports/sales");
        req.addHeader(DeviceContextFilter.TERMINAL_HEADER, "FLEX-POS");
        MockHttpServletResponse res = new MockHttpServletResponse();
        FilterChain chain = mock(FilterChain.class);

        filter.doFilter(req, res, chain);

        assertEquals(200, res.getStatus());
        verify(chain).doFilter(req, res);
    }
}
