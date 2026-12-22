package com.kaknnea.pos.security;

import com.kaknnea.pos.config.WebSocketOriginPatterns;
import com.kaknnea.pos.dto.PurchasingWorkflowDtos;
import com.kaknnea.pos.dto.ReceiptDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.BusinessSettingsRepository;
import com.kaknnea.pos.repository.PurchaseAttachmentRepository;
import com.kaknnea.pos.service.EmailService;
import com.kaknnea.pos.service.PurchaseActivityService;
import com.kaknnea.pos.service.PurchaseAttachmentService;
import org.junit.jupiter.api.Test;
import org.springframework.mock.env.MockEnvironment;
import org.springframework.mail.javamail.JavaMailSender;

import java.math.BigDecimal;
import java.util.List;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.Mockito.mock;

class SecurityHardeningTest {

    @Test
    void webSocketOriginPatterns_omitsWildcardLanInProd() {
        MockEnvironment prod = new MockEnvironment().withProperty("spring.profiles.active", "prod");
        prod.setActiveProfiles("prod");
        List<String> patterns = List.of(WebSocketOriginPatterns.resolve("https://pos.example.com", prod));
        assertEquals(List.of("https://pos.example.com"), patterns);
        assertFalse(patterns.stream().anyMatch(p -> p.contains("192.168") || p.contains("localhost:*")));
    }

    @Test
    void emailService_escapesHtmlInReceiptEmailBody() {
        EmailService emailService = new EmailService(mock(BusinessSettingsRepository.class), mock(JavaMailSender.class));
        ReceiptDtos.ReceiptResponse receipt = new ReceiptDtos.ReceiptResponse();
        receipt.setSaleId(1L);
        receipt.setSaleNumber("S-<script>alert(1)</script>");
        receipt.setBusinessName("<img src=x onerror=alert(1)>");
        receipt.setTotal(new BigDecimal("10.00"));
        receipt.setPaidAmount(new BigDecimal("10.00"));

        ReceiptDtos.ReceiptLine line = new ReceiptDtos.ReceiptLine();
        line.setNameEn("Latte <script>xss</script>");
        line.setModifierSummary("<b>extra</b>");
        line.setQty(BigDecimal.ONE);
        line.setLineTotal(new BigDecimal("10.00"));
        receipt.setLines(List.of(line));

        String html = emailService.buildReceiptEmailHtml(receipt, "Bob <script>bad()</script>");
        assertFalse(html.contains("<script>"));
        assertFalse(html.contains("<img src=x"));
        assertTrue(html.contains("&lt;script&gt;"));
        assertTrue(html.contains("&lt;b&gt;extra&lt;/b&gt;"));
    }

    @Test
    void purchaseAttachmentService_rejectsDangerousUrlSchemes() {
        PurchaseAttachmentService svc = new PurchaseAttachmentService(
                mock(PurchaseAttachmentRepository.class),
                mock(PurchaseActivityService.class));

        for (String badUrl : List.of(
                "javascript:alert(1)",
                "data:text/html,<script>alert(1)</script>",
                "file:///etc/passwd",
                "//evil.example.com/payload.pdf")) {
            PurchasingWorkflowDtos.PurchaseAttachmentRequest req = new PurchasingWorkflowDtos.PurchaseAttachmentRequest();
            req.setDocumentType("PO");
            req.setDocumentId(1L);
            req.setFileName("doc.pdf");
            req.setFileUrl(badUrl);
            assertThrows(ApiException.class, () -> svc.create(req), "Should reject " + badUrl);
        }
    }
}
