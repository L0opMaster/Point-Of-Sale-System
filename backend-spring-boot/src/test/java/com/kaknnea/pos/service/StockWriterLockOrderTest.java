package com.kaknnea.pos.service;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyLong;
import static org.mockito.Mockito.inOrder;
import static org.mockito.Mockito.lenient;
import static org.mockito.Mockito.times;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import com.kaknnea.pos.LockSequence;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.ProductUnitConversion;
import com.kaknnea.pos.domain.ProductionOrder;
import com.kaknnea.pos.domain.ProductionOrderLine;
import com.kaknnea.pos.domain.ProductionRecipe;
import com.kaknnea.pos.domain.Sale;
import com.kaknnea.pos.domain.SaleLine;
import com.kaknnea.pos.domain.Shift;
import com.kaknnea.pos.domain.StockItem;
import com.kaknnea.pos.domain.StockTransfer;
import com.kaknnea.pos.domain.StockTransferLine;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.dto.ProductConversionDtos;
import com.kaknnea.pos.dto.ProductionDtos;
import com.kaknnea.pos.repository.*;
import com.kaknnea.pos.security.StoreAccessService;
import java.math.BigDecimal;
import java.util.ArrayList;
import java.util.List;
import java.util.Optional;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.InOrder;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.mockito.junit.jupiter.MockitoSettings;
import org.mockito.quality.Strictness;
import org.springframework.test.util.ReflectionTestUtils;

/**
 * The intended lock acquisition order of every multi-product stock writer, asserted on the CALLS to the two
 * lock-taking repositories (not on sorted output values): the product row first, then its stock row, products in
 * ASCENDING id whatever order the lines / recipe / request name them in, and - for a transfer - the lower store id's
 * stock row before the higher's. Opposite-direction transfers, productions, conversions and sales over the same
 * products therefore take their locks in the same order and cannot each hold what the other wants next.
 */
@ExtendWith(MockitoExtension.class)
@MockitoSettings(strictness = Strictness.LENIENT)
class StockWriterLockOrderTest {

    @Mock ProductRepository productRepository;
    @Mock StockItemRepository stockItemRepository;
    @Mock StockMovementRepository stockMovementRepository;
    @Mock StoreAccessService storeAccess;

    private static <T> T withId(T entity, long id) {
        ReflectionTestUtils.setField(entity, "id", id);
        return entity;
    }

    private Product product(long id) {
        Product p = withId(new Product(), id);
        p.setNameEn("P" + id);
        p.setTrackInventory(true);
        return p;
    }

    private Store store(long id) {
        Store s = withId(new Store(), id);
        s.setName("S" + id);
        return s;
    }

    @BeforeEach
    void lockQueriesAlwaysSucceed() {
        lenient().when(productRepository.findByIdForUpdate(anyLong()))
                .thenAnswer(inv -> Optional.of(product(inv.getArgument(0))));
        lenient().when(stockItemRepository.findByProductIdAndStoreIdForUpdate(anyLong(), anyLong()))
                .thenAnswer(inv -> {
                    StockItem s = new StockItem();
                    s.setProduct(product(inv.getArgument(0)));
                    s.setStore(store(inv.getArgument(1)));
                    s.setQuantity(new BigDecimal("1000"));
                    return Optional.of(s);
                });
        lenient().when(stockItemRepository.save(any(StockItem.class))).thenAnswer(inv -> inv.getArgument(0));
    }

    // ── StockTransferService.complete ───────────────────────────────────

    private StockTransferService transferService(StockTransferRepository transfers, StockTransfer transfer) {
        when(transfers.findFromStoreIdById(55L)).thenReturn(Optional.of(transfer.getFromStore().getId()));
        when(transfers.findByIdForUpdate(55L)).thenReturn(Optional.of(transfer));
        when(transfers.save(any(StockTransfer.class))).thenAnswer(inv -> inv.getArgument(0));
        return new StockTransferService(transfers, org.mockito.Mockito.mock(StoreRepository.class), productRepository,
                stockItemRepository, stockMovementRepository, storeAccess);
    }

    private StockTransfer transfer(long fromStore, long toStore, long... productIdsInLineOrder) {
        StockTransfer t = withId(new StockTransfer(), 55L);
        t.setStatus("DRAFT");
        t.setFromStore(store(fromStore));
        t.setToStore(store(toStore));
        List<StockTransferLine> lines = new ArrayList<>();
        for (long pid : productIdsInLineOrder) {
            StockTransferLine line = new StockTransferLine();
            line.setTransfer(t);
            line.setProduct(product(pid));
            line.setQuantity(BigDecimal.ONE);
            lines.add(line);
        }
        t.setLines(lines);
        return t;
    }

    @Test
    void transferComplete_locksProductsAscending_andTheLowerStoreRowFirst_whenSourceIsTheHigherStore() {
        StockTransfer t = transfer(8, 3, 9, 5, 2); // lines named 9, 5, 2
        transferService(org.mockito.Mockito.mock(StockTransferRepository.class), t).complete(55L);

        InOrder o = inOrder(productRepository, stockItemRepository);
        for (long pid : new long[] {2, 5, 9}) {
            o.verify(productRepository).findByIdForUpdate(pid);
            o.verify(stockItemRepository).findByProductIdAndStoreIdForUpdate(pid, 3L); // lower store first
            o.verify(stockItemRepository).findByProductIdAndStoreIdForUpdate(pid, 8L);
        }
        assertEquals(List.of("P2", "S2@3", "S2@8", "P5", "S5@3", "S5@8", "P9", "S9@3", "S9@8"),
                LockSequence.firstAcquisitions(productRepository, stockItemRepository));
    }

    @Test
    void transferComplete_locksTheLowerStoreRowFirst_whenSourceIsTheLowerStore() {
        StockTransfer t = transfer(3, 8, 9, 5, 2);
        transferService(org.mockito.Mockito.mock(StockTransferRepository.class), t).complete(55L);
        // A->B and B->A over the same products take the same sequence: the destination row is not locked first
        assertEquals(List.of("P2", "S2@3", "S2@8", "P5", "S5@3", "S5@8", "P9", "S9@3", "S9@8"),
                LockSequence.firstAcquisitions(productRepository, stockItemRepository));
    }

    // ── ProductionService (start / cancel / complete) ───────────────────

    private ProductionOrder order(String status, long... componentIdsInOrderLineOrder) {
        Store store = store(1);
        ProductionRecipe recipe = withId(new ProductionRecipe(), 1L);
        recipe.setName("R");
        recipe.setOutputQuantity(BigDecimal.ONE);
        recipe.setOutputProduct(product(100));
        ProductionOrder o = withId(new ProductionOrder(), 7L);
        o.setRecipe(recipe);
        o.setStore(store);
        o.setStatus(status);
        o.setPlannedQuantity(BigDecimal.ONE);
        o.setProducedQuantity(BigDecimal.ZERO);
        o.setWasteQuantity(BigDecimal.ZERO);
        List<ProductionOrderLine> lines = new ArrayList<>();
        long lineId = 1;
        for (long pid : componentIdsInOrderLineOrder) {
            ProductionOrderLine l = withId(new ProductionOrderLine(), lineId++);
            l.setProductionOrder(o);
            l.setComponentProduct(product(pid));
            l.setPlannedQuantity(BigDecimal.ONE);
            l.setConsumedQuantity(BigDecimal.ONE);
            lines.add(l);
        }
        o.setLines(lines);
        return o;
    }

    private ProductionService productionService(ProductionOrderRepository orders, ProductionOrder order,
            List<ProductionOrderLine> locked) {
        when(orders.findStoreIdById(7L)).thenReturn(Optional.of(1L));
        when(orders.findByIdForUpdate(7L)).thenReturn(Optional.of(order));
        when(orders.findLinesForUpdate(7L)).thenReturn(locked);
        when(orders.save(any(ProductionOrder.class))).thenAnswer(inv -> inv.getArgument(0));
        return new ProductionService(org.mockito.Mockito.mock(ProductionRecipeRepository.class), orders,
                productRepository, stockItemRepository, stockMovementRepository, storeAccess);
    }

    private static List<ProductionOrderLine> byComponentId(ProductionOrder o) {
        return o.getLines().stream()
                .sorted(java.util.Comparator.comparing(l -> l.getComponentProduct().getId())).toList();
    }

    @Test
    void productionStart_locksComponentsInTheOrderOfTheLockingLineQuery_notTheOrderLineOrder() {
        ProductionOrder o = order("DRAFT", 9, 5, 2); // the order names 9, 5, 2
        ProductionOrderRepository orders = org.mockito.Mockito.mock(ProductionOrderRepository.class);
        productionService(orders, o, byComponentId(o)).startOrder(7L);

        InOrder in = inOrder(orders, productRepository, stockItemRepository);
        in.verify(orders).findByIdForUpdate(7L);          // order row
        in.verify(orders).findLinesForUpdate(7L);         // then its lines
        for (long pid : new long[] {2, 5, 9}) {
            in.verify(productRepository).findByIdForUpdate(pid);
            in.verify(stockItemRepository).findByProductIdAndStoreIdForUpdate(pid, 1L);
        }
        assertEquals(List.of("P2", "S2@1", "P5", "S5@1", "P9", "S9@1"),
                LockSequence.firstAcquisitions(productRepository, stockItemRepository));
    }

    @Test
    void productionCancel_returnsComponentsInTheSameAscendingOrder() {
        ProductionOrder o = order("IN_PROGRESS", 9, 5, 2);
        ProductionOrderRepository orders = org.mockito.Mockito.mock(ProductionOrderRepository.class);
        productionService(orders, o, byComponentId(o)).cancelOrder(7L, null);
        assertEquals(List.of("P2", "S2@1", "P5", "S5@1", "P9", "S9@1"),
                LockSequence.firstAcquisitions(productRepository, stockItemRepository));
    }

    @Test
    void productionComplete_locksTheOrderThenItsLines_beforeTheOutputProduct() {
        ProductionOrder o = order("IN_PROGRESS", 9, 5, 2);
        ProductionOrderRepository orders = org.mockito.Mockito.mock(ProductionOrderRepository.class);
        ProductionDtos.CompleteOrderRequest req = new ProductionDtos.CompleteOrderRequest();
        req.setProducedQuantity(BigDecimal.ONE);
        req.setWasteQuantity(BigDecimal.ZERO);
        productionService(orders, o, byComponentId(o)).completeOrder(7L, req);

        InOrder in = inOrder(orders, productRepository, stockItemRepository);
        in.verify(orders).findByIdForUpdate(7L);
        in.verify(orders).findLinesForUpdate(7L);
        in.verify(productRepository).findByIdForUpdate(100L);
        in.verify(stockItemRepository).findByProductIdAndStoreIdForUpdate(100L, 1L);
    }

    // ── ProductConversionService.execute ────────────────────────────────

    private List<String> convert(long sourceId, long targetId) {
        ProductUnitConversionRepository conversions = org.mockito.Mockito.mock(ProductUnitConversionRepository.class);
        ProductConversionService service = new ProductConversionService(conversions, productRepository,
                org.mockito.Mockito.mock(UnitRepository.class), stockItemRepository, stockMovementRepository, storeAccess);
        ProductUnitConversion c = withId(new ProductUnitConversion(), 4L);
        c.setSourceProduct(product(sourceId));
        c.setTargetProduct(product(targetId));
        c.setRatio(BigDecimal.TEN);
        c.setActive(true);
        when(storeAccess.requireStoreAccess(1L)).thenReturn(store(1));
        when(conversions.findById(4L)).thenReturn(Optional.of(c));
        ProductConversionDtos.ConversionExecuteRequest r = new ProductConversionDtos.ConversionExecuteRequest();
        r.setConversionId(4L);
        r.setStoreId(1L);
        r.setSourceQuantity(BigDecimal.ONE);
        service.execute(r);
        return LockSequence.firstAcquisitions(productRepository, stockItemRepository);
    }

    @Test
    void conversion_locksTheLowerProductIdFirst_whicheverIsTheSource() {
        assertEquals(List.of("P2", "S2@1", "P9", "S9@1"), convert(9, 2), "source 9 -> target 2: the target (lower) first");
    }

    @Test
    void conversion_locksTheLowerProductIdFirst_whenTheSourceIsTheLowerOne() {
        assertEquals(List.of("P2", "S2@1", "P9", "S9@1"), convert(2, 9));
    }

    // ── SaleService (deduct, void, refund) ──────────────────────────────

    private SaleService saleService(StoreRepository storeRepository) {
        return new SaleService(org.mockito.Mockito.mock(SaleRepository.class), productRepository, stockItemRepository,
                stockMovementRepository, org.mockito.Mockito.mock(PaymentRepository.class),
                org.mockito.Mockito.mock(SaleDiscountRepository.class), org.mockito.Mockito.mock(CustomerRepository.class),
                org.mockito.Mockito.mock(CustomerCreditAccountRepository.class), org.mockito.Mockito.mock(ShiftRepository.class),
                org.mockito.Mockito.mock(BusinessSettingsRepository.class), org.mockito.Mockito.mock(TableRepository.class),
                org.mockito.Mockito.mock(PdfService.class), org.mockito.Mockito.mock(AuditService.class),
                org.mockito.Mockito.mock(CashEventService.class), org.mockito.Mockito.mock(UserRepository.class),
                storeRepository, org.mockito.Mockito.mock(org.springframework.security.crypto.password.PasswordEncoder.class),
                org.mockito.Mockito.mock(PriceListService.class), org.mockito.Mockito.mock(CreditCollectionService.class),
                org.mockito.Mockito.mock(CustomerCreditAllocationRepository.class), org.mockito.Mockito.mock(EmailService.class),
                org.mockito.Mockito.mock(CurrencySettingRepository.class), org.mockito.Mockito.mock(DiningSessionService.class),
                org.mockito.Mockito.mock(QrOrderBroadcastService.class), org.mockito.Mockito.mock(KitchenTicketService.class),
                org.mockito.Mockito.mock(OrderAuditLogService.class), org.mockito.Mockito.mock(LoyaltyService.class));
    }

    /** A sale whose lines name the products in the order given - 9, 2, 5, then 2 again. */
    private Sale sale(boolean alreadyDeducted) {
        Shift shift = new Shift();
        shift.setStore(store(1));
        Sale sale = withId(new Sale(), 10L);
        sale.setShift(shift);
        sale.setLines(new ArrayList<>());
        long lineId = 1;
        for (long pid : new long[] {9, 2, 5, 2}) {
            SaleLine line = withId(new SaleLine(), lineId++);
            line.setSale(sale);
            line.setProduct(product(pid));
            line.setQuantity(BigDecimal.ONE);
            line.setStockDeductedQuantity(alreadyDeducted ? BigDecimal.ONE : BigDecimal.ZERO);
            line.setRefundedQuantity(BigDecimal.ZERO);
            sale.getLines().add(line);
        }
        sale.setStockApplied(alreadyDeducted);
        return sale;
    }

    private static final List<String> ASCENDING = List.of("P2", "S2@1", "P5", "S5@1", "P9", "S9@1");

    @Test
    void saleDeduction_locksProductsAscending_evenThoughTheLinesAreNot() {
        ReflectionTestUtils.invokeMethod(saleService(org.mockito.Mockito.mock(StoreRepository.class)),
                "applyStockForSale", sale(false));
        assertEquals(ASCENDING, LockSequence.firstAcquisitions(productRepository, stockItemRepository));
    }

    @Test
    void saleStockValidation_locksProductsAscending_beforeAnyLineIsChecked() {
        Sale s = sale(false);
        ReflectionTestUtils.invokeMethod(saleService(org.mockito.Mockito.mock(StoreRepository.class)),
                "validateSaleStockAvailable", s, true, (Shift) null);
        assertEquals(ASCENDING, LockSequence.firstAcquisitions(productRepository, stockItemRepository));
    }

    @Test
    void saleVoid_locksProductsAscending() {
        ReflectionTestUtils.invokeMethod(saleService(org.mockito.Mockito.mock(StoreRepository.class)),
                "restoreDeductedStock", sale(true));
        assertEquals(ASCENDING, LockSequence.firstAcquisitions(productRepository, stockItemRepository));
    }

    @Test
    void saleRefund_locksProductsAscending() {
        Sale s = sale(true);
        List<com.kaknnea.pos.dto.SaleDtos.RefundLineRequest> req = new ArrayList<>();
        for (SaleLine line : s.getLines()) {
            com.kaknnea.pos.dto.SaleDtos.RefundLineRequest r = new com.kaknnea.pos.dto.SaleDtos.RefundLineRequest();
            r.setSaleLineId(line.getId());
            r.setQuantity(BigDecimal.ONE);
            req.add(r);
        }
        ReflectionTestUtils.invokeMethod(saleService(org.mockito.Mockito.mock(StoreRepository.class)),
                "applyReturnStock", s, req);
        assertEquals(ASCENDING, LockSequence.firstAcquisitions(productRepository, stockItemRepository));
    }

    @Test
    void aSaleWithNothingToDeduct_locksNothingAndNeedsNoStore() {
        Sale s = sale(true); // every line already fully deducted
        StoreRepository stores = org.mockito.Mockito.mock(StoreRepository.class);
        s.setShift(null); // no resolvable store: it must not be asked for
        ReflectionTestUtils.invokeMethod(saleService(stores), "applyStockForSale", s);
        assertEquals(List.of(), LockSequence.firstAcquisitions(productRepository, stockItemRepository));
    }
}
