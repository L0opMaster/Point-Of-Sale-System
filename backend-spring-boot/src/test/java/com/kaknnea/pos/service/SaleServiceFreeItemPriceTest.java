package com.kaknnea.pos.service;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.Mockito.lenient;

import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.dto.SaleDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.*;
import java.lang.reflect.InvocationTargetException;
import java.lang.reflect.Method;
import java.math.BigDecimal;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.mockito.junit.jupiter.MockitoSettings;
import org.mockito.quality.Strictness;
import org.springframework.security.crypto.password.PasswordEncoder;

/**
 * A product the store gives away must be sellable.
 *
 * <p>Reported from the shop floor: adding "Paper Cup" (priced $0) to a cart and
 * pressing Charge failed with
 * {@code Sale failed: No price configured for product: Paper Cup}, even though
 * the cart showed $0 and its totals were correct. The sale could not be
 * completed at all — a hard blocker, not a cosmetic fault.
 *
 * <p>Two independent causes, both fixed, and both pinned here:
 *
 * <ol>
 *   <li>the POS did not send {@code unitPrice} at all, so the backend fell back
 *       to the product's stored price (fixed in
 *       {@code cart_totals.dart} — see that call site);</li>
 *   <li>the backend treated an explicit {@code 0} as "not supplied"
 *       ({@code requested &gt; 0}), so even a correctly-sent free item fell
 *       through to the base price — and a product whose stored price is also 0
 *       was then rejected as "no price configured".</li>
 * </ol>
 *
 * <p>Fixing only (1) is not enough: the fix must survive a product whose own
 * stored price is zero, which is exactly what a give-away item is.
 *
 * <p>{@link SaleService#resolveUnitPrice} is private, so it is invoked
 * reflectively. That is deliberate: driving the whole {@code create} pipeline
 * would need a dozen unrelated stubs (shift, store, loyalty, audit, tax) and
 * would fail for reasons that have nothing to do with pricing. This tests the
 * one method that decides the price.
 */
@ExtendWith(MockitoExtension.class)
@MockitoSettings(strictness = Strictness.LENIENT)
class SaleServiceFreeItemPriceTest {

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
    @Mock private UserRepository userRepository;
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
    private Method resolveUnitPrice;

    @BeforeEach
    void setUp() throws Exception {
        service = new SaleService(saleRepository, productRepository, stockItemRepository,
                stockMovementRepository, paymentRepository, saleDiscountRepository,
                customerRepository, creditAccountRepository, shiftRepository,
                businessSettingsRepository, tableRepository, pdfService, auditService,
                cashEventService, userRepository, storeRepository, passwordEncoder,
                priceListService, creditCollectionService, creditAllocationRepository,
                emailService, currencySettingRepository, diningSessionService, broadcastService,
                kitchenTicketService, orderAuditLogService, loyaltyService);

        resolveUnitPrice = SaleService.class.getDeclaredMethod(
                "resolveUnitPrice", SaleDtos.SaleLineRequest.class, Product.class,
                com.kaknnea.pos.domain.Customer.class);
        resolveUnitPrice.setAccessible(true);
    }

    /** A product priced at [price] — null means "no price stored at all". */
    private Product product(String nameEn, String price) {
        Product p = new Product();
        p.setId(1L);
        p.setNameEn(nameEn);
        p.setNameKm(nameEn);
        p.setPrice(price == null ? null : new BigDecimal(price));
        return p;
    }

    private SaleDtos.SaleLineRequest line(String unitPrice, String qty) {
        SaleDtos.SaleLineRequest l = new SaleDtos.SaleLineRequest();
        l.setProductId(1L);
        if (unitPrice != null) {
            l.setUnitPrice(new BigDecimal(unitPrice));
        }
        l.setQuantity(new BigDecimal(qty));
        return l;
    }

    private BigDecimal priceFor(Product product, SaleDtos.SaleLineRequest line) {
        try {
            return (BigDecimal) resolveUnitPrice.invoke(service, line, product, null);
        } catch (InvocationTargetException e) {
            // Surface the service's own exception, not the reflection wrapper,
            // so hasMessageContaining assertions read naturally.
            if (e.getCause() instanceof RuntimeException re) {
                throw re;
            }
            throw new AssertionError("resolveUnitPrice threw", e.getCause());
        } catch (ReflectiveOperationException e) {
            throw new AssertionError("could not invoke resolveUnitPrice", e);
        }
    }

    @Test
    @DisplayName("an explicitly free item (unitPrice 0) is priced 0, not rejected")
    void freeItem_explicitZeroPrice_isAccepted() {
        // The reported case: the POS sends the price it displayed, which is 0.
        BigDecimal price = priceFor(product("Paper Cup", "0"), line("0", "2"));

        assertThat(price)
                .as("a give-away item must be priced at 0, not rejected")
                .isEqualByComparingTo(BigDecimal.ZERO);
    }

    @Test
    @DisplayName("an explicitly free item works even when the product has NO stored price")
    void freeItem_productWithNullPrice_isAccepted() {
        // Cause (2) in its purest form: before the fix this threw
        // "No price configured for product", because a 0 request price did not
        // count as an override and the stored price was null.
        BigDecimal price = priceFor(product("Paper Cup", null), line("0", "1"));

        assertThat(price).isEqualByComparingTo(BigDecimal.ZERO);
    }

    @Test
    @DisplayName("a positive explicit price still overrides the stored price")
    void positivePrice_stillOverrides() {
        BigDecimal price = priceFor(product("Milk Tea", "2"), line("3", "1"));

        assertThat(price)
                .as("an explicit price must win over the product's own price, "
                        + "otherwise a manual override would be ignored")
                .isEqualByComparingTo(new BigDecimal("3"));
    }

    @Test
    @DisplayName("omitting unitPrice still resolves from the product's stored price")
    void omittedPrice_fallsBackToStoredPrice() {
        BigDecimal price = priceFor(product("Iced Coffee", "3"), line(null, "1"));

        assertThat(price)
                .as("a null request price must still mean 'not supplied'")
                .isEqualByComparingTo(new BigDecimal("3"));
    }

    @Test
    @DisplayName("omitting unitPrice on an unpriced product still fails loudly")
    void omittedPrice_unpricedProduct_stillThrows() {
        // The guard must keep protecting this case: nothing was supplied AND
        // nothing is stored, so there is genuinely no price to charge. Silently
        // charging 0 here would give away a product the store may sell.
        assertThatThrownBy(() -> priceFor(product("Unpriced", null), line(null, "1")))
                .isInstanceOf(ApiException.class)
                .hasMessageContaining("No price configured for product");
    }

    @Test
    @DisplayName("a negative explicit price is clamped to zero, never charged")
    void negativePrice_isClamped() {
        // A negative price on a sale line would be a credit, not a sale — it
        // must never reduce the amount due.
        BigDecimal price = priceFor(product("Weird", "5"), line("-3", "1"));

        assertThat(price).isEqualByComparingTo(BigDecimal.ZERO);
    }
}
