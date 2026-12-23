package com.kaknnea.pos.service;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.lenient;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.ProductionOrder;
import com.kaknnea.pos.domain.ProductionRecipe;
import com.kaknnea.pos.domain.StockItem;
import com.kaknnea.pos.domain.StockMovement;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.dto.ProductionDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.ProductRepository;
import com.kaknnea.pos.repository.ProductionOrderRepository;
import com.kaknnea.pos.repository.ProductionRecipeRepository;
import com.kaknnea.pos.repository.StockItemRepository;
import com.kaknnea.pos.repository.StockMovementRepository;
import com.kaknnea.pos.security.StoreAccessService;
import java.math.BigDecimal;
import java.util.List;
import java.util.Optional;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.ArgumentCaptor;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.test.util.ReflectionTestUtils;

/**
 * Completing a production order: the output item's stock must go up by
 * produced - waste, which is what its two movements (PRODUCTION_IN +produced,
 * WASTE -waste) add up to. Before the fix the waste was logged but never taken
 * off the stock, so history said 3 and the stock said 4.
 */
@ExtendWith(MockitoExtension.class)
class ProductionServiceCompleteOrderTest {

    @Mock ProductionRecipeRepository recipeRepository;
    @Mock ProductionOrderRepository orderRepository;
    @Mock ProductRepository productRepository;
    @Mock StoreAccessService storeAccess;
    @Mock StockItemRepository stockItemRepository;
    @Mock StockMovementRepository stockMovementRepository;

    ProductionService service;
    StockItem outputStock;
    ProductionOrder order;

    @BeforeEach
    void setUp() {
        service = new ProductionService(recipeRepository, orderRepository, productRepository,
                stockItemRepository, stockMovementRepository, storeAccess);

        Store store = new Store();
        ReflectionTestUtils.setField(store, "id", 1L);
        store.setName("Main Store");

        Product output = new Product();
        ReflectionTestUtils.setField(output, "id", 281L);
        output.setNameEn("TEST Cola 6-Pack");

        ProductionRecipe recipe = new ProductionRecipe();
        ReflectionTestUtils.setField(recipe, "id", 1L);
        recipe.setName("6-Pack recipe");
        recipe.setOutputProduct(output);

        order = new ProductionOrder();
        ReflectionTestUtils.setField(order, "id", 7L);
        order.setRecipe(recipe);
        order.setStore(store);
        order.setStatus("IN_PROGRESS");
        order.setPlannedQuantity(new BigDecimal("4"));

        outputStock = new StockItem();
        outputStock.setProduct(output);
        outputStock.setStore(store);
        outputStock.setQuantity(BigDecimal.ZERO);

        // The order's store is read as a scalar, authorized, and only then is the order loaded - under a row lock.
        when(orderRepository.findStoreIdById(7L)).thenReturn(Optional.of(1L));
        // lenient: the unauthorized test must (and does) stop before the order is ever locked.
        lenient().when(orderRepository.findByIdForUpdate(7L)).thenReturn(Optional.of(order));
        // lenient: the two refusal tests stop before reaching these.
        lenient().when(productRepository.findByIdForUpdate(281L)).thenReturn(Optional.of(output));
        lenient().when(stockItemRepository.findByProductIdAndStoreIdForUpdate(281L, 1L)).thenReturn(Optional.of(outputStock));
        lenient().when(orderRepository.save(any(ProductionOrder.class))).thenAnswer(i -> i.getArgument(0));
    }

    private ProductionDtos.CompleteOrderRequest request(String produced, String waste) {
        ProductionDtos.CompleteOrderRequest r = new ProductionDtos.CompleteOrderRequest();
        r.setProducedQuantity(new BigDecimal(produced));
        r.setWasteQuantity(new BigDecimal(waste));
        return r;
    }

    @Test
    void wasteIsTakenOffTheStockItAddsUp() {
        service.completeOrder(7L, request("4", "1"));

        // 4 produced, 1 wasted -> 3 on the shelf.
        assertEquals(0, new BigDecimal("3").compareTo(outputStock.getQuantity()));

        ArgumentCaptor<StockMovement> moves = ArgumentCaptor.forClass(StockMovement.class);
        verify(stockMovementRepository, org.mockito.Mockito.times(2)).save(moves.capture());
        BigDecimal movementTotal = moves.getAllValues().stream()
                .map(StockMovement::getQuantity)
                .reduce(BigDecimal.ZERO, BigDecimal::add);
        // The movement log adds up to the stock — history and stock agree.
        assertEquals(0, movementTotal.compareTo(outputStock.getQuantity()));
    }

    @Test
    void noWasteAddsEverythingProduced() {
        service.completeOrder(7L, request("4", "0"));

        assertEquals(0, new BigDecimal("4").compareTo(outputStock.getQuantity()));
        verify(stockMovementRepository, org.mockito.Mockito.times(1)).save(any(StockMovement.class));
    }

    @Test
    void wasteMoreThanProducedIsRefused() {
        assertThrows(ApiException.class, () -> service.completeOrder(7L, request("4", "5")));

        assertEquals(0, BigDecimal.ZERO.compareTo(outputStock.getQuantity()));
        verify(stockMovementRepository, never()).save(any(StockMovement.class));
    }

    @Test
    void negativeWasteIsRefused() {
        assertThrows(ApiException.class, () -> service.completeOrder(7L, request("4", "-1")));

        verify(stockMovementRepository, never()).save(any(StockMovement.class));
    }

    @Test
    void theOrdersStoreIsAuthorizedBeforeTheOrderIsLocked() {
        service.completeOrder(7L, request("4", "0"));

        org.mockito.InOrder inOrder = org.mockito.Mockito.inOrder(orderRepository, storeAccess);
        inOrder.verify(orderRepository).findStoreIdById(7L);
        inOrder.verify(storeAccess).requireStoreAccess(1L);
        inOrder.verify(orderRepository).findByIdForUpdate(7L);
    }

    @Test
    void anUnauthorizedCallerChangesNothingAndNeverLocksTheOrder() {
        when(storeAccess.requireStoreAccess(1L))
                .thenThrow(new org.springframework.security.access.AccessDeniedException("Not authorized for this store"));

        assertThrows(org.springframework.security.access.AccessDeniedException.class,
                () -> service.completeOrder(7L, request("4", "0")));

        assertEquals(0, BigDecimal.ZERO.compareTo(outputStock.getQuantity()));
        assertEquals("IN_PROGRESS", order.getStatus());
        verify(orderRepository, never()).findByIdForUpdate(any());
        verify(stockItemRepository, never()).findByProductIdAndStoreIdForUpdate(any(), any());
        verify(stockMovementRepository, never()).save(any(StockMovement.class));
    }

    @Test
    void ingredientCostsFoldIntoOutputProductCost() {
        Product sugar = new Product();
        ReflectionTestUtils.setField(sugar, "id", 10L);
        sugar.setCost(new BigDecimal("2.50"));
        com.kaknnea.pos.domain.ProductionOrderLine line = new com.kaknnea.pos.domain.ProductionOrderLine();
        line.setComponentProduct(sugar);
        line.setConsumedQuantity(new BigDecimal("4")); // 4 * 2.50 = 10.00
        when(orderRepository.findLinesForUpdate(7L)).thenReturn(List.of(line));
        when(stockItemRepository.totalOnHandLocked(281L)).thenReturn(BigDecimal.ZERO);

        service.completeOrder(7L, request("2", "0")); // 10.00 / 2 = 5.00 per output unit

        assertEquals(0, new BigDecimal("5.00").compareTo(order.getRecipe().getOutputProduct().getCost()));
    }
}
