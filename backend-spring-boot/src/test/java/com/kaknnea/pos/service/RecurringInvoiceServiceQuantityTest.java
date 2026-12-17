package com.kaknnea.pos.service;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.lenient;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import com.fasterxml.jackson.databind.DeserializationFeature;
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.node.JsonNodeFactory;
import com.kaknnea.pos.domain.RecurringInvoiceTemplate;
import com.kaknnea.pos.dto.RecurringInvoiceDtos;
import com.kaknnea.pos.dto.SaleDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.CustomerRepository;
import com.kaknnea.pos.repository.RecurringInvoiceTemplateRepository;
import com.kaknnea.pos.util.BusinessTime;
import java.math.BigDecimal;
import java.util.List;
import java.util.Optional;
import org.junit.jupiter.api.Disabled;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;
import org.mockito.ArgumentCaptor;
import org.mockito.InjectMocks;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

/**
 * Database-free: recurring-invoice templates and generation against mocked repositories and a mocked
 * {@link SaleService}. No Spring context, no MySQL.
 *
 * <p>Limits of what a mock can show (so these are NOT claims about production behaviour that they cannot make):
 * <ul>
 *   <li>The batch-isolation test checks the per-template {@code try/catch} in {@code generateDueInvoices}. Whether a
 *       failure inside the real, transactional {@code SaleService.create} marks the surrounding transaction
 *       rollback-only, so the whole batch still fails at commit, needs a real transaction manager and a database. That
 *       remains a required integration test.</li>
 *   <li>{@code SaleService.create} is a mock, so nothing here shows the real service rejecting an empty or invalid sale.</li>
 * </ul>
 *
 * <p>Stage 7: the template validation and the refusal to generate from unreadable {@code lines_json} now exist
 * ({@code RecurringInvoiceService.parseLines} / {@code requireValidLines}); the tests that waited for them are enabled
 * and none is {@link Disabled} any more.
 */
@ExtendWith(MockitoExtension.class)
class RecurringInvoiceServiceQuantityTest {

    @Mock private RecurringInvoiceTemplateRepository templateRepository;
    @Mock private CustomerRepository customerRepository;
    @Mock private SaleService saleService;

    @InjectMocks private RecurringInvoiceService service;

    /** Reads numbers as BigDecimal and keeps their scale: Jackson's default node factory would strip 1.250 to 1.25. */
    private static final ObjectMapper EXACT = new ObjectMapper()
            .enable(DeserializationFeature.USE_BIG_DECIMAL_FOR_FLOATS)
            .setNodeFactory(JsonNodeFactory.withExactBigDecimals(true));

    // ── fixtures ────────────────────────────────────────────────────────

    private static RecurringInvoiceDtos.RecurringLineItem item(String quantity) {
        RecurringInvoiceDtos.RecurringLineItem line = new RecurringInvoiceDtos.RecurringLineItem();
        line.setProductId(5L);
        line.setQuantity(new BigDecimal(quantity));
        line.setUnitPrice(new BigDecimal("2.00"));
        return line;
    }

    private static RecurringInvoiceDtos.CreateRequest createRequest(String quantity) {
        RecurringInvoiceDtos.CreateRequest request = new RecurringInvoiceDtos.CreateRequest();
        request.setName("Weekly flour");
        request.setFrequency("WEEKLY");
        request.setNextRunDate(BusinessTime.today().toString());
        request.setLines(List.of(item(quantity)));
        return request;
    }

    private static RecurringInvoiceTemplate dueTemplate(long id, String linesJson) {
        RecurringInvoiceTemplate t = new RecurringInvoiceTemplate();
        t.setId(id);
        t.setName("Template " + id);
        t.setFrequency("DAILY");
        t.setIntervalCount(1);
        t.setNextRunDate(BusinessTime.today());
        t.setLinesJson(linesJson);
        return t;
    }

    private static SaleDtos.SaleResponse createdSale(long id) {
        SaleDtos.SaleResponse response = new SaleDtos.SaleResponse();
        response.setId(id);
        return response;
    }

    private static final String LINE_0_375 =
            "[{\"productId\":5,\"quantity\":0.375,\"unitPrice\":2.00,\"lineDiscount\":0}]";

    // ── a valid quantity survives create and generation exactly ─────────

    @ParameterizedTest
    @ValueSource(strings = {"1", "0.001", "0.375", "1.250", "999999.999", "1000000.000"})
    void create_validQuantity_isStoredInLinesJsonExactly(String quantity) throws Exception {
        when(templateRepository.save(any(RecurringInvoiceTemplate.class))).thenAnswer(invocation -> {
            RecurringInvoiceTemplate t = invocation.getArgument(0);
            t.setId(1L);
            return t;
        });

        service.create(createRequest(quantity));

        ArgumentCaptor<RecurringInvoiceTemplate> saved = ArgumentCaptor.forClass(RecurringInvoiceTemplate.class);
        verify(templateRepository).save(saved.capture());
        JsonNode lines = EXACT.readTree(saved.getValue().getLinesJson());
        assertEquals(1, lines.size());
        assertEquals(new BigDecimal(quantity), lines.get(0).get("quantity").decimalValue(),
                "lines_json must hold the quantity as entered, not rounded or rescaled");
    }

    @Test
    void generate_passesTheTemplateQuantityToTheSaleUnchanged() {
        RecurringInvoiceTemplate template = dueTemplate(1L, LINE_0_375);
        when(templateRepository.findByActiveTrueAndNextRunDateLessThanEqual(any())).thenReturn(List.of(template));
        when(saleService.create(any(SaleDtos.SaleCreateRequest.class))).thenReturn(createdSale(77L));

        int generated = service.generateDueInvoices();

        assertEquals(1, generated);
        ArgumentCaptor<SaleDtos.SaleCreateRequest> request = ArgumentCaptor.forClass(SaleDtos.SaleCreateRequest.class);
        verify(saleService).create(request.capture());
        assertEquals(1, request.getValue().getLines().size());
        assertEquals("0.375", request.getValue().getLines().get(0).getQuantity().toPlainString());
        assertEquals(1, template.getOccurrencesCount());
        assertEquals(77L, template.getLastInvoiceId());
    }

    // ── one template failing must not stop or hide the others ───────────

    @Test
    void generate_aFailingTemplate_doesNotSuppressTheNextTemplate_andIsNotCountedOrAdvanced() {
        RecurringInvoiceTemplate failing = dueTemplate(1L, LINE_0_375);
        RecurringInvoiceTemplate healthy = dueTemplate(2L, LINE_0_375);
        when(templateRepository.findByActiveTrueAndNextRunDateLessThanEqual(any()))
                .thenReturn(List.of(failing, healthy));
        when(saleService.create(any(SaleDtos.SaleCreateRequest.class)))
                .thenThrow(new ApiException("Insufficient stock"))
                .thenReturn(createdSale(78L));

        int generated = service.generateDueInvoices();

        assertEquals(1, generated, "only the template that produced an invoice is counted");
        assertEquals(0, failing.getOccurrencesCount(), "a failed template must not advance");
        assertEquals(1, healthy.getOccurrencesCount());
        assertEquals(78L, healthy.getLastInvoiceId());
        verify(templateRepository).save(healthy);
        verify(templateRepository, never()).save(failing);
    }

    // ── invalid template lines and quantities (now implemented) ────────

    /**
     * FUTURE REQUIREMENT: today a template whose {@code lines_json} cannot be read is parsed as an EMPTY line list
     * ({@code parseLines} swallows the exception), so generation goes ahead and calls {@code SaleService.create} with no
     * lines instead of failing. A template with unreadable or invalid lines must fail at generation, create no sale, and
     * stay un-advanced, while other templates still generate.
     */
    @ParameterizedTest
    @ValueSource(strings = {
            "this is not json",
            "{\"productId\":5}",
            "[{\"productId\":5,\"quantity\":\"abc\",\"unitPrice\":2.00}]",
            "[{\"productId\":5,\"quantity\":0,\"unitPrice\":2.00}]",
            "[{\"productId\":5,\"quantity\":0.3751,\"unitPrice\":2.00}]"})
    void generate_aTemplateWithInvalidLinesJson_createsNoSale_andIsNotAdvanced(String linesJson) {
        RecurringInvoiceTemplate bad = dueTemplate(1L, linesJson);
        when(templateRepository.findByActiveTrueAndNextRunDateLessThanEqual(any())).thenReturn(List.of(bad));
        // lenient: unused once generation refuses the template; today it is what lets the defect show as a created sale
        lenient().when(saleService.create(any(SaleDtos.SaleCreateRequest.class))).thenReturn(createdSale(99L));

        int generated = service.generateDueInvoices();

        assertEquals(0, generated);
        verify(saleService, never()).create(any());
        assertEquals(0, bad.getOccurrencesCount());
        verify(templateRepository, never()).save(any());
    }

    /**
     * FUTURE REQUIREMENT: {@code create} and {@code update} perform no quantity validation, so zero, negative, 4-decimal
     * and over-limit quantities are stored. Each must be rejected with an {@link ApiException}, with nothing saved. The
     * smallest overshoot of the sale-line limit is used; {@code 1000000.000} itself is accepted (see the valid-quantity
     * test above).
     */
    @ParameterizedTest
    @ValueSource(strings = {"0", "0.000", "-1", "-0.001", "0.0001", "1.2345", "1000000.001"})
    void create_invalidQuantity_isRejected_andNothingIsSaved(String quantity) {
        // lenient: unused once validation rejects first; today it lets the invalid template be stored
        lenient().when(templateRepository.save(any(RecurringInvoiceTemplate.class)))
                .thenAnswer(invocation -> invocation.getArgument(0));
        assertThrows(ApiException.class, () -> service.create(createRequest(quantity)));
        verify(templateRepository, never()).save(any());
    }

    @ParameterizedTest
    @ValueSource(strings = {"0", "0.000", "-1", "-0.001", "0.0001", "1.2345", "1000000.001"})
    void update_invalidQuantity_isRejected_andTheTemplateKeepsItsLines(String quantity) {
        RecurringInvoiceTemplate existing = dueTemplate(1L, LINE_0_375);
        when(templateRepository.findById(1L)).thenReturn(Optional.of(existing));
        lenient().when(templateRepository.save(any(RecurringInvoiceTemplate.class)))
                .thenAnswer(invocation -> invocation.getArgument(0));
        RecurringInvoiceDtos.UpdateRequest request = new RecurringInvoiceDtos.UpdateRequest();
        request.setLines(List.of(item(quantity)));

        assertThrows(ApiException.class, () -> service.update(1L, request));

        assertEquals(LINE_0_375, existing.getLinesJson());
        verify(templateRepository, never()).save(any());
    }
}
