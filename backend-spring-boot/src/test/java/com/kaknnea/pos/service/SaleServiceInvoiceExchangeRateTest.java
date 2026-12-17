package com.kaknnea.pos.service;

import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.kaknnea.pos.dto.ReceiptDtos;
import com.kaknnea.pos.repository.BusinessSettingsRepository;
import com.kaknnea.pos.repository.CurrencySettingRepository;
import com.kaknnea.pos.repository.CustomerCreditAccountRepository;
import com.kaknnea.pos.repository.CustomerCreditAllocationRepository;
import com.kaknnea.pos.repository.CustomerRepository;
import com.kaknnea.pos.repository.PaymentRepository;
import com.kaknnea.pos.repository.ProductRepository;
import com.kaknnea.pos.repository.SaleDiscountRepository;
import com.kaknnea.pos.repository.SaleRepository;
import com.kaknnea.pos.repository.ShiftRepository;
import com.kaknnea.pos.repository.StockItemRepository;
import com.kaknnea.pos.repository.StockMovementRepository;
import com.kaknnea.pos.repository.StoreRepository;
import com.kaknnea.pos.repository.TableRepository;
import java.math.BigDecimal;
import java.time.Instant;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.test.util.ReflectionTestUtils;

/**
 * Locks in the reported feature request: the backend-generated invoice PDF
 * (standard A4 and thermal variants, {@code GET /api/pos/sales/{id}/invoice.pdf})
 * previously had no exchange-rate/riel line at all, even though
 * {@code Sale.exchangeRateKhr} was already captured at sale creation time and
 * exposed on {@link ReceiptDtos.ReceiptResponse} — the data existed, nothing
 * rendered it. Exercises the two private HTML-generation methods directly via
 * reflection (same approach other SaleService unit tests in this package use
 * for private methods) rather than a full MockMvc + PDF-byte round trip,
 * since these methods do their own pure string formatting and don't need a
 * real database.
 */
@ExtendWith(MockitoExtension.class)
class SaleServiceInvoiceExchangeRateTest {

    @Mock private SaleRepository saleRepository;
    @Mock private ProductRepository productRepository;
    @Mock private StockItemRepository stockItemRepository;
    @Mock private StockMovementRepository stockMovementRepository;
    @Mock private PaymentRepository paymentRepository;
    @Mock private SaleDiscountRepository saleDiscountRepository;
    @Mock private CustomerRepository customerRepository;
    @Mock private CustomerCreditAccountRepository creditAccountRepository;
    @Mock private ShiftRepository shiftRepository;
    @Mock private BusinessSettingsRepository businessSettingsRepository;
    @Mock private TableRepository tableRepository;
    @Mock private PdfService pdfService;
    @Mock private AuditService auditService;
    @Mock private CashEventService cashEventService;
    @Mock private com.kaknnea.pos.repository.UserRepository userRepository;
    @Mock private StoreRepository storeRepository;
    @Mock private PasswordEncoder passwordEncoder;
    @Mock private PriceListService priceListService;
    @Mock private CreditCollectionService creditCollectionService;
    @Mock private CustomerCreditAllocationRepository creditAllocationRepository;
    @Mock private EmailService emailService;
    @Mock private CurrencySettingRepository currencySettingRepository;
    @Mock private DiningSessionService diningSessionService;
    @Mock private QrOrderBroadcastService broadcastService;
    @Mock private KitchenTicketService kitchenTicketService;
    @Mock private OrderAuditLogService orderAuditLogService;
    @Mock private LoyaltyService loyaltyService;

    private SaleService service;

    @BeforeEach
    void setUp() {
        service = new SaleService(saleRepository, productRepository, stockItemRepository,
                stockMovementRepository, paymentRepository, saleDiscountRepository,
                customerRepository, creditAccountRepository, shiftRepository,
                businessSettingsRepository, tableRepository, pdfService, auditService,
                cashEventService, userRepository, storeRepository, passwordEncoder,
                priceListService, creditCollectionService, creditAllocationRepository,
                emailService, currencySettingRepository, diningSessionService, broadcastService,
                kitchenTicketService, orderAuditLogService, loyaltyService);
    }

    private ReceiptDtos.ReceiptResponse usdReceipt(BigDecimal exchangeRateKhr) {
        ReceiptDtos.ReceiptResponse receipt = new ReceiptDtos.ReceiptResponse();
        receipt.setSaleId(1L);
        receipt.setSaleNumber("SR-2026-00001");
        receipt.setCreatedAt(Instant.now().toString());
        receipt.setCurrency("USD");
        receipt.setSubtotal(new BigDecimal("10.00"));
        receipt.setTaxAmount(BigDecimal.ZERO);
        receipt.setTotal(new BigDecimal("10.00"));
        receipt.setPaidAmount(new BigDecimal("10.00"));
        receipt.setLines(java.util.List.of());
        receipt.setExchangeRateKhr(exchangeRateKhr);
        return receipt;
    }

    @Test
    void standardInvoice_showsExchangeRateAndRielTotal_forAUsdSale() {
        ReceiptDtos.ReceiptResponse receipt = usdReceipt(new BigDecimal("4100"));

        String html = ReflectionTestUtils.invokeMethod(service, "generateStandardInvoiceHtml", receipt);

        assertTrue(html.contains("Exchange rate: 1 USD = 4,100 KHR"),
                "standard invoice must show the frozen rate: " + html);
        // $10.00 * 4,100 = 41,000 riel.
        assertTrue(html.contains("Total (Riel): 41,000"),
                "standard invoice must show the converted riel total: " + html);
    }

    @Test
    void standardInvoice_omitsExchangeRate_whenNoRateWasFrozen() {
        ReceiptDtos.ReceiptResponse receipt = usdReceipt(null);

        String html = ReflectionTestUtils.invokeMethod(service, "generateStandardInvoiceHtml", receipt);

        assertFalse(html.contains("Exchange rate"),
                "must not show a fabricated rate when none was ever recorded");
    }

    @Test
    void standardInvoice_omitsExchangeRate_forAKhrSale() {
        ReceiptDtos.ReceiptResponse receipt = usdReceipt(new BigDecimal("4100"));
        receipt.setCurrency("KHR");

        String html = ReflectionTestUtils.invokeMethod(service, "generateStandardInvoiceHtml", receipt);

        assertFalse(html.contains("Exchange rate"),
                "a KHR-denominated sale has nothing to convert");
    }

    @Test
    void thermalInvoice_showsBilingualExchangeRateAndRielTotal_forAUsdSale() {
        ReceiptDtos.ReceiptResponse receipt = usdReceipt(new BigDecimal("4100"));

        String html = ReflectionTestUtils.invokeMethod(service, "generateThermalReceiptHtml", receipt);

        assertTrue(html.contains("អត្រាប្តូរប្រាក់ / Exchange rate"),
                "thermal receipt must show the bilingual exchange-rate label: " + html);
        assertTrue(html.contains("41,000"),
                "thermal receipt must show the converted riel total: " + html);
    }

    @Test
    void thermalInvoice_omitsExchangeRate_forAKhrSale() {
        ReceiptDtos.ReceiptResponse receipt = usdReceipt(new BigDecimal("4100"));
        receipt.setCurrency("KHR");

        String html = ReflectionTestUtils.invokeMethod(service, "generateThermalReceiptHtml", receipt);

        assertFalse(html.contains("Exchange rate"));
    }
}
