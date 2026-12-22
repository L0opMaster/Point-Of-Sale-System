package com.kaknnea.pos.service;

import com.kaknnea.pos.controller.AuthAliasController;
import com.kaknnea.pos.controller.PaymentController;
import com.kaknnea.pos.domain.BusinessSettings;
import com.kaknnea.pos.domain.Shift;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.dto.PaymentDtos;
import com.kaknnea.pos.dto.SecurityDtos;
import com.kaknnea.pos.dto.ShiftDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.exception.GlobalExceptionHandler;
import com.kaknnea.pos.repository.BusinessSettingsRepository;
import com.kaknnea.pos.repository.CashEventRepository;
import com.kaknnea.pos.repository.CurrencySettingRepository;
import com.kaknnea.pos.repository.InvoiceSettingsRepository;
import com.kaknnea.pos.repository.PaymentMethodRepository;
import com.kaknnea.pos.repository.SaleRepository;
import com.kaknnea.pos.repository.ShiftRepository;
import com.kaknnea.pos.repository.StoreRepository;
import com.kaknnea.pos.repository.UserRepository;
import com.kaknnea.pos.security.AuthorityService;
import com.kaknnea.pos.security.StoreAccessService;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.http.MediaType;
import org.springframework.security.access.AccessDeniedException;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.test.util.ReflectionTestUtils;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;

import java.math.BigDecimal;
import java.util.Optional;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

@ExtendWith(MockitoExtension.class)
class PhaseCBackendFixesTest {

    @Mock private ShiftRepository shiftRepository;
    @Mock private UserRepository userRepository;
    @Mock private StoreRepository storeRepository;
    @Mock private CashEventRepository cashEventRepository;
    @Mock private SaleRepository saleRepository;
    @Mock private AuditService auditService;
    @Mock private CashEventService cashEventService;
    @Mock private PasswordEncoder passwordEncoder;
    @Mock private RegisterService registerService;
    @Mock private ShiftCashService shiftCashService;
    @Mock private ZReportService zReportService;
    @Mock private StoreAccessService storeAccess;
    @Mock private StoreScopeGuard storeScope;
    @Mock private AuthorityService authorityService;

    @AfterEach
    void clearSecurityContext() {
        SecurityContextHolder.clearContext();
    }

    @Test
    void authAliasController_exposesChangeUsername() throws Exception {
        AuthService authService = mock(AuthService.class);
        var resp = new SecurityDtos.UsernameChangeResponse();
        resp.setMessage("Username updated");
        resp.setUsername("new_user");
        when(authService.changeUsername(eq("cashier@example.com"), any())).thenReturn(resp);

        MockMvc mvc = MockMvcBuilders.standaloneSetup(new AuthAliasController(authService))
                .setControllerAdvice(new GlobalExceptionHandler())
                .build();

        mvc.perform(post("/auth/change-username")
                        .principal(new UsernamePasswordAuthenticationToken("cashier@example.com", "pw"))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"currentPassword\":\"Password123!\",\"newUsername\":\"new_user\"}"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.username").value("new_user"));
    }

    @Test
    void paymentController_preserves400_403_andMapsUnexpectedRefundErrorTo500() throws Exception {
        PaymentService paymentService = mock(PaymentService.class);
        PaymentController controller = new PaymentController();
        ReflectionTestUtils.setField(controller, "paymentService", paymentService);

        MockMvc mvc = MockMvcBuilders.standaloneSetup(controller)
                .setControllerAdvice(new GlobalExceptionHandler())
                .build();

        when(paymentService.updatePayment(eq(1L), any(PaymentDtos.UpdatePaymentRequest.class)))
                .thenThrow(new ApiException("Bad payment update"));
        mvc.perform(put("/api/payments/1")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"status\":\"COMPLETED\"}"))
                .andExpect(status().isBadRequest());

        when(paymentService.deletePayment(1L, "oops"))
                .thenThrow(new AccessDeniedException("Not allowed"));
        mvc.perform(delete("/api/payments/1").param("reason", "oops"))
                .andExpect(status().isForbidden());

        when(paymentService.refundPayment(any(PaymentDtos.RefundPaymentRequest.class)))
                .thenThrow(new IllegalStateException("Unexpected DB failure"));
        mvc.perform(post("/api/payments/1/refund")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"refundAmount\":5}"))
                .andExpect(status().isInternalServerError());
    }

    @Test
    void settingsService_getBusinessWithStoreIdChecksStoreAccess() {
        BusinessSettingsRepository repo = mock(BusinessSettingsRepository.class);
        BusinessSettings bs = new BusinessSettings();
        bs.setBusinessName("Test Co");
        when(repo.findFirstByOrderByIdAsc()).thenReturn(Optional.of(bs));

        SettingsService settingsService = new SettingsService(
                repo, mock(InvoiceSettingsRepository.class), mock(PaymentMethodRepository.class),
                mock(CurrencySettingRepository.class), mock(UnitService.class), auditService,
                userRepository, new com.fasterxml.jackson.databind.ObjectMapper(),
                mock(org.springframework.context.ApplicationEventPublisher.class));
        ReflectionTestUtils.setField(settingsService, "storeAccess", storeAccess);
        when(storeAccess.requireStoreAccess(99L)).thenThrow(new AccessDeniedException("Denied"));

        assertThrows(AccessDeniedException.class, () -> settingsService.getBusiness(99L));
        verify(storeAccess).requireStoreAccess(99L);
    }

    @Test
    void shiftService_openDeduplicatesByClientRef() {
        SecurityContextHolder.getContext().setAuthentication(
                new UsernamePasswordAuthenticationToken("cashier@example.com", "pw", java.util.List.of()));
        User actor = new User();
        actor.setId(1L);
        actor.setEmail("cashier@example.com");
        when(userRepository.findByEmail("cashier@example.com")).thenReturn(Optional.of(actor));

        Store store = new Store();
        store.setId(2L);
        store.setName("Main Store");
        Shift existing = new Shift();
        existing.setId(42L);
        existing.setStatus("OPEN");
        existing.setStore(store);
        existing.setOpenedBy(actor);
        existing.setOpeningCash(new BigDecimal("100.00"));
        existing.setClientRef("shift-ref-1");

        when(shiftRepository.findByClientRef("shift-ref-1")).thenReturn(Optional.of(existing));
        when(shiftCashService.breakdown(existing)).thenReturn(new ShiftCashService.Breakdown(
                new BigDecimal("100.00"), BigDecimal.ZERO, BigDecimal.ZERO, BigDecimal.ZERO, BigDecimal.ZERO, new BigDecimal("100.00")));

        ShiftService service = new ShiftService(
                shiftRepository, userRepository, storeRepository, cashEventRepository, saleRepository,
                auditService, cashEventService, passwordEncoder, registerService, shiftCashService,
                zReportService, storeAccess, storeScope, authorityService);

        ShiftDtos.OpenShiftRequest req = new ShiftDtos.OpenShiftRequest();
        req.setOpeningCash(new BigDecimal("100.00"));
        req.setClientRef("  shift-ref-1  ");

        ShiftDtos.ShiftResponse resp = service.open(req);
        assertEquals(42L, resp.getId());
        verify(storeAccess).requireStoreAccess(2L);
        verify(shiftRepository, never()).saveAndFlush(any());
    }

    @Test
    void pdfService_rendersLatinAndKhmerHtmlWithoutError() {
        PdfService pdfService = new PdfService();
        byte[] pdf = pdfService.renderHtmlToPdf(
                "<html><body style=\"font-family:'Noto Sans Khmer','Noto Sans',Arial,sans-serif;\">"
                        + "<h1>Receipt #001 - សួស្តី</h1><p>Total: $12.50</p></body></html>");
        assertNotNull(pdf);
        assertTrue(pdf.length > 500);
    }
}
