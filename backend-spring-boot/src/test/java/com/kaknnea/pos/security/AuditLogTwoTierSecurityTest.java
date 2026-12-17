package com.kaknnea.pos.security;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.kaknnea.pos.domain.AuditLog;
import com.kaknnea.pos.repository.AuditLogRepository;
import com.kaknnea.pos.service.AuditService;
import com.kaknnea.pos.service.FeatureModuleService;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.Test;
import org.mockito.ArgumentCaptor;
import org.springframework.data.domain.PageImpl;
import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.domain.Specification;
import org.springframework.mock.web.MockHttpServletRequest;
import org.springframework.mock.web.MockHttpServletResponse;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.test.util.ReflectionTestUtils;

import java.time.Instant;
import java.util.List;
import java.util.Set;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyInt;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.Mockito.*;

class AuditLogTwoTierSecurityTest {

    @AfterEach
    void tearDown() {
        SecurityContextHolder.clearContext();
    }

    @Test
    void auditLogsModuleMappingAndInterceptorGate() throws Exception {
        assertEquals(FeatureModuleService.AUDIT_LOGS, FeatureModuleService.moduleForPermission("AUDIT_LOGS_VIEW"));
        assertEquals(FeatureModuleService.AUDIT_LOGS, FeatureModuleInterceptor.moduleForPath("/api/audit-logs"));
        assertNull(FeatureModuleInterceptor.moduleForPath("/api/platform/audit-logs"));
        assertNull(FeatureModuleInterceptor.moduleForPath("/api/audit-logs/client-event"));

        FeatureModuleService fms = mock(FeatureModuleService.class);
        when(fms.isEnabled(FeatureModuleService.AUDIT_LOGS)).thenReturn(false);
        FeatureModuleInterceptor interceptor = new FeatureModuleInterceptor(fms);

        // OWNER blocked with 403 MODULE_DISABLED when AUDIT_LOGS is OFF
        SecurityContextHolder.getContext().setAuthentication(
                new UsernamePasswordAuthenticationToken("owner@store.com", null,
                        List.of(new SimpleGrantedAuthority("ROLE_OWNER"), new SimpleGrantedAuthority("PERM_AUDIT_LOGS_VIEW"))));
        MockHttpServletRequest req = new MockHttpServletRequest("GET", "/api/audit-logs");
        MockHttpServletResponse res = new MockHttpServletResponse();
        assertFalse(interceptor.preHandle(req, res, new Object()));
        assertEquals(403, res.getStatus());
        assertTrue(res.getContentAsString().contains("MODULE_DISABLED"));

        // SUPER_ADMIN always allowed on /api/platform/audit-logs even when AUDIT_LOGS is OFF
        SecurityContextHolder.getContext().setAuthentication(
                new UsernamePasswordAuthenticationToken("super.admin@kaknnea.local", null,
                        List.of(new SimpleGrantedAuthority("ROLE_SUPER_ADMIN"))));
        MockHttpServletRequest saReq = new MockHttpServletRequest("GET", "/api/platform/audit-logs");
        MockHttpServletResponse saRes = new MockHttpServletResponse();
        assertTrue(interceptor.preHandle(saReq, saRes, new Object()));
    }

    @Test
    void auditInterceptorCapturesAllTriggersAndSkipsSelfLogging() {
        AuditService auditService = mock(AuditService.class);
        AuditLogInterceptor interceptor = new AuditLogInterceptor(auditService);

        SecurityContextHolder.getContext().setAuthentication(
                new UsernamePasswordAuthenticationToken("cashier@store.com", null,
                        List.of(new SimpleGrantedAuthority("ROLE_CASHIER"))));

        // Every trigger: GET, POST, PUT, PATCH, DELETE captured with X-Client-App
        for (String method : List.of("GET", "POST", "PUT", "PATCH", "DELETE")) {
            MockHttpServletRequest req = new MockHttpServletRequest(method, "/api/products/42");
            req.addHeader(AuditLogInterceptor.CLIENT_APP_HEADER, "POS_DESKTOP");
            req.addHeader("X-Store-Id", "1");
            MockHttpServletResponse res = new MockHttpServletResponse();
            res.setStatus(200);
            interceptor.afterCompletion(req, res, new Object(), null);
        }

        // Viewing the audit log itself must NOT self-log
        MockHttpServletRequest selfGet = new MockHttpServletRequest("GET", "/api/audit-logs");
        interceptor.afterCompletion(selfGet, new MockHttpServletResponse(), new Object(), null);
        MockHttpServletRequest platformGet = new MockHttpServletRequest("GET", "/api/platform/audit-logs");
        interceptor.afterCompletion(platformGet, new MockHttpServletResponse(), new Object(), null);

        ArgumentCaptor<String> methodCap = ArgumentCaptor.forClass(String.class);
        ArgumentCaptor<String> appCap = ArgumentCaptor.forClass(String.class);
        ArgumentCaptor<String> scopeCap = ArgumentCaptor.forClass(String.class);
        verify(auditService, times(5)).recordHttpEventAsync(
                scopeCap.capture(), appCap.capture(), any(), any(), any(), any(), any(),
                methodCap.capture(), anyString(), anyInt(), anyString(), anyString(), any(), anyString());

        assertEquals(List.of("GET", "POST", "PUT", "PATCH", "DELETE"), methodCap.getAllValues());
        assertTrue(appCap.getAllValues().stream().allMatch("POS_DESKTOP"::equals));
        assertTrue(scopeCap.getAllValues().stream().allMatch(AuditService.SCOPE_CLIENT::equals));
    }

    @Test
    void platformActionsTaggedAsPlatformScope() {
        AuditService auditService = mock(AuditService.class);
        AuditLogInterceptor interceptor = new AuditLogInterceptor(auditService);

        SecurityContextHolder.getContext().setAuthentication(
                new UsernamePasswordAuthenticationToken("super.admin@kaknnea.local", null,
                        List.of(new SimpleGrantedAuthority("ROLE_SUPER_ADMIN"))));

        MockHttpServletRequest req = new MockHttpServletRequest("PUT", "/api/platform/modules/AUDIT_LOGS");
        req.addHeader(AuditLogInterceptor.CLIENT_APP_HEADER, "ADMIN_WEB");
        MockHttpServletResponse res = new MockHttpServletResponse();
        res.setStatus(200);
        interceptor.afterCompletion(req, res, new Object(), null);

        verify(auditService, times(1)).recordHttpEventAsync(
                eq(AuditService.SCOPE_PLATFORM), eq("ADMIN_WEB"), eq("super.admin@kaknnea.local"),
                eq("SUPER_ADMIN"), isNull(), isNull(), any(),
                eq("PUT"), eq("/api/platform/modules/AUDIT_LOGS"), eq(200),
                eq("UPDATE"), eq("MODULES"), isNull(), anyString());
    }

    @Test
    @SuppressWarnings("unchecked")
    void clientSearchAppliesEnabledSinceCutoffAndStoreScope() {
        AuditLogRepository repo = mock(AuditLogRepository.class);
        when(repo.findAll(any(Specification.class), any(Pageable.class)))
                .thenReturn(new PageImpl<AuditLog>(List.of()));

        AuditService service = new AuditService(repo, new ObjectMapper());
        FeatureModuleService fms = mock(FeatureModuleService.class);
        when(fms.enabledSince(FeatureModuleService.AUDIT_LOGS)).thenReturn(Instant.now());
        StoreAccessService sas = mock(StoreAccessService.class);
        when(sas.hasAllStoresAccess()).thenReturn(false);
        when(sas.usableStoreIds()).thenReturn(Set.of());
        ReflectionTestUtils.setField(service, "featureModuleService", fms);
        ReflectionTestUtils.setField(service, "storeAccess", sas);

        // Manager with no assigned stores gets empty page immediately without querying DB
        var empty = service.searchClient(null, null, null, null, null, null, null, null, 0, 25);
        assertEquals(0, empty.totalElements());
        verify(repo, never()).findAll(any(Specification.class), any(Pageable.class));

        // Manager with store 1 queries DB with CLIENT scope & enabledSince cutoff
        when(sas.usableStoreIds()).thenReturn(Set.of(1L));
        service.searchClient("GET", "POS_DESKTOP", null, null, null, null, null, null, 0, 25);
        verify(repo, times(1)).findAll(any(Specification.class), any(Pageable.class));
        verify(fms, atLeastOnce()).enabledSince(FeatureModuleService.AUDIT_LOGS);
    }
}
