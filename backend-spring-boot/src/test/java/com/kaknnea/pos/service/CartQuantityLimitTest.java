package com.kaknnea.pos.service;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;

import com.kaknnea.pos.domain.Cart;
import com.kaknnea.pos.domain.CartItem;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.exception.GlobalExceptionHandler;
import com.kaknnea.pos.repository.CartItemRepository;
import com.kaknnea.pos.repository.CartRepository;
import com.kaknnea.pos.repository.CustomerRepository;
import com.kaknnea.pos.repository.ProductRepository;
import com.kaknnea.pos.repository.StoreRepository;
import java.lang.reflect.Method;
import java.math.BigDecimal;
import java.util.ArrayList;
import java.util.Optional;
import org.junit.jupiter.api.BeforeEach;
import com.kaknnea.pos.exception.CartValidationException;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.InjectMocks;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.http.HttpStatus;
import org.springframework.http.HttpStatusCode;
import org.springframework.http.ResponseEntity;
import org.springframework.web.method.annotation.ExceptionHandlerMethodResolver;

/**
 * Database-free: the cart quantity limits (10,000 per add/update request, 100,000 merged per item) as they behave today,
 * plus how {@link GlobalExceptionHandler} maps the exceptions they throw. Mocked repositories only; no Spring context.
 *
 * <p>The cart is looked up with {@code findWithDetailsById} (the entity-graph query), so that is what is stubbed here.
 *
 * <p>Stage 7: both limits now throw {@code CartValidationException}, which {@code GlobalExceptionHandler} maps to HTTP 400
 * with the standard body, so the HTTP-status test is enabled (nothing is {@link Disabled}). The assertion is written on the
 * OUTCOME (service exception, then advice mapping), not on a specific exception type.
 */
@ExtendWith(MockitoExtension.class)
class CartQuantityLimitTest {

    @Mock private CartRepository cartRepository;
    @Mock private CartItemRepository cartItemRepository;
    @Mock private ProductRepository productRepository;
    @Mock private CustomerRepository customerRepository;
    @Mock private StoreRepository storeRepository;

    @InjectMocks private CartService cartService;

    private Cart cart;
    private Product product;

    @BeforeEach
    void setUp() {
        product = new Product();
        product.setId(1L);
        product.setNameEn("Khmer Coffee");
        product.setPrice(new BigDecimal("2.50"));

        cart = new Cart();
        cart.setId(1L);
        cart.setStatus(Cart.CartStatus.ACTIVE);
        cart.setTotalAmount(BigDecimal.ZERO);
        cart.setItemCount(0);
        cart.setItems(new ArrayList<>());
    }

    private CartItem existingItem(int quantity) {
        CartItem item = new CartItem();
        item.setId(7L);
        item.setCart(cart);
        item.setProduct(product);
        item.setQuantity(quantity);
        item.setUnitPrice(product.getPrice());
        item.setDiscountAmount(BigDecimal.ZERO);
        item.calculateTotal();
        return item;
    }

    private void stubCartAndProduct() {
        when(cartRepository.findWithDetailsById(1L)).thenReturn(Optional.of(cart));
        when(productRepository.findById(1L)).thenReturn(Optional.of(product));
    }

    // ── per-request limit: 10,000 ───────────────────────────────────────

    @Test
    void add_exactlyTenThousand_isAccepted() {
        stubCartAndProduct();
        when(cartItemRepository.findByCartIdAndProductId(1L, 1L)).thenReturn(Optional.empty());
        when(cartItemRepository.save(any(CartItem.class))).thenAnswer(invocation -> invocation.getArgument(0));

        CartItem saved = cartService.addItemToCart(1L, 1L, 10_000);

        assertEquals(10_000, saved.getQuantity());
        assertEquals(0, new BigDecimal("25000.00").compareTo(saved.getTotalPrice()));
    }

    @Test
    void add_aboveTenThousand_isRejected_beforeAnyRepositoryIsTouched() {
        assertThrows(IllegalArgumentException.class, () -> cartService.addItemToCart(1L, 1L, 10_001));

        verifyNoInteractions(cartRepository, cartItemRepository, productRepository);
    }

    @Test
    void update_aboveTenThousand_isRejected_andNothingIsSaved() {
        assertThrows(IllegalArgumentException.class, () -> cartService.updateCartItemQuantity(1L, 7L, 10_001));

        verifyNoInteractions(cartItemRepository, cartRepository);
    }

    // ── merged limit: 100,000 per item ──────────────────────────────────

    @Test
    void add_toAnExistingItem_mergingUpToExactlyOneHundredThousand_isAccepted() {
        stubCartAndProduct();
        CartItem existing = existingItem(90_000);
        when(cartItemRepository.findByCartIdAndProductId(1L, 1L)).thenReturn(Optional.of(existing));
        when(cartItemRepository.save(any(CartItem.class))).thenAnswer(invocation -> invocation.getArgument(0));

        CartItem saved = cartService.addItemToCart(1L, 1L, 10_000);

        assertEquals(100_000, saved.getQuantity());
    }

    @Test
    void add_toAnExistingItem_mergingPastOneHundredThousand_isRejected_andTheItemIsNotChanged() {
        stubCartAndProduct();
        CartItem existing = existingItem(90_001);
        when(cartItemRepository.findByCartIdAndProductId(1L, 1L)).thenReturn(Optional.of(existing));

        // each request is within its own 10,000 limit; only the merged total (100,001) is over
        assertThrows(IllegalArgumentException.class, () -> cartService.addItemToCart(1L, 1L, 10_000));

        assertEquals(90_001, existing.getQuantity(), "a rejected merge must leave the stored quantity alone");
        verify(cartItemRepository, never()).save(any());
        verify(cartRepository, never()).save(any());
    }

    // ── how the advice maps exceptions ──────────────────────────────────

    /** What {@link GlobalExceptionHandler} would answer for {@code thrown}, resolved the way Spring MVC resolves it. */
    private static HttpStatusCode httpStatusFor(Throwable thrown) throws Exception {
        Method handler = new ExceptionHandlerMethodResolver(GlobalExceptionHandler.class).resolveMethodByThrowable(thrown);
        assertNotNull(handler, "no @ExceptionHandler matches " + thrown.getClass().getName());
        Object response = handler.invoke(new GlobalExceptionHandler(), thrown);
        return ((ResponseEntity<?>) response).getStatusCode();
    }

    /** Sanity check of the helper itself, against behaviour that is correct today. */
    @Test
    void anApiException_isAnsweredWithHttp400() throws Exception {
        assertEquals(HttpStatus.BAD_REQUEST, httpStatusFor(new ApiException("Quantity cannot exceed 10000")));
    }

    /**
     * Both cart limits must answer HTTP 400 with the standard error body. They throw a {@link CartValidationException}
     * (an {@link IllegalArgumentException}), which has its own 400 handler; a bare IllegalArgumentException would fall into
     * the catch-all 500.
     */
    @Test
    void quantityLimitViolations_areAnsweredWithHttp400_notHttp500() throws Exception {
        RuntimeException perRequest =
                assertThrows(RuntimeException.class, () -> cartService.addItemToCart(1L, 1L, 10_001));
        assertEquals(HttpStatus.BAD_REQUEST, httpStatusFor(perRequest), "per-request limit (10,000)");

        stubCartAndProduct();
        when(cartItemRepository.findByCartIdAndProductId(1L, 1L)).thenReturn(Optional.of(existingItem(90_001)));
        RuntimeException merged =
                assertThrows(RuntimeException.class, () -> cartService.addItemToCart(1L, 1L, 10_000));
        assertEquals(HttpStatus.BAD_REQUEST, httpStatusFor(merged), "merged limit (100,000)");
    }
}
