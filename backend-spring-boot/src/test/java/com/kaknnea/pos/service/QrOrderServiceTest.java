package com.kaknnea.pos.service;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.kaknnea.pos.domain.ModifierGroup;
import com.kaknnea.pos.domain.ModifierOption;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.RestaurantTable;
import com.kaknnea.pos.domain.Sale;
import com.kaknnea.pos.domain.TicketOperationLog;
import com.kaknnea.pos.dto.ProductDtos;
import com.kaknnea.pos.dto.QrPublicDtos;
import com.kaknnea.pos.dto.SettingsDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.CategoryRepository;
import com.kaknnea.pos.repository.ProductRepository;
import com.kaknnea.pos.repository.SaleRepository;
import com.kaknnea.pos.repository.TableRepository;
import com.kaknnea.pos.repository.TicketOperationLogRepository;
import java.math.BigDecimal;
import java.util.ArrayList;
import java.util.List;
import java.util.Optional;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.*;

@ExtendWith(MockitoExtension.class)
class QrOrderServiceTest {

    @Mock
    private TableRepository tableRepository;
    @Mock
    private SaleRepository saleRepository;
    @Mock
    private ProductRepository productRepository;
    @Mock
    private CategoryRepository categoryRepository;
    @Mock
    private TicketOperationLogRepository ticketOperationLogRepository;
    @Mock
    private SettingsService settingsService;
    @Mock
    private QrOrderBroadcastService broadcastService;
    @Mock
    private ProductService productService;
    @Mock
    private SaleService saleService;
    @Mock
    private DiningSessionService diningSessionService;

    private QrOrderService qrOrderService;

    @BeforeEach
    void setUp() {
        qrOrderService = new QrOrderService(tableRepository, saleRepository, productRepository, categoryRepository,
                ticketOperationLogRepository, settingsService, broadcastService, productService, saleService,
                diningSessionService, new ObjectMapper());

        SettingsDtos.SettingsResponse settings = new SettingsDtos.SettingsResponse();
        settings.setCurrency("KHR");
        settings.setBusinessName("KAKASHI");
        lenient().when(settingsService.get()).thenReturn(settings);
        // Matches the pre-tax-mode default (no stub -> "no tax") so these
        // tests, which aren't about tax, keep pricing lines the same way.
        lenient().when(settingsService.currentTaxContext())
                .thenReturn(new com.kaknnea.pos.util.TaxCalculator.TaxContext(
                        com.kaknnea.pos.util.TaxCalculator.TaxMode.NONE, 0));

        lenient().when(saleRepository.save(any(Sale.class))).thenAnswer(invocation -> {
            Sale sale = invocation.getArgument(0);
            if (sale.getId() == null) {
                sale.setId(500L);
            }
            return sale;
        });
    }

    private RestaurantTable table(String token, String status, boolean active) {
        RestaurantTable table = new RestaurantTable();
        table.setId(15L);
        table.setTableNumber("T05");
        table.setDisplayName("Table 5");
        table.setSection("First Floor");
        table.setStatus(status);
        table.setIsActive(active);
        table.setQrToken(token);
        return table;
    }

    private Product product(long id, BigDecimal price, boolean active, boolean sellable) {
        Product product = new Product();
        product.setId(id);
        product.setNameEn("Iced Coffee");
        product.setNameKm("កាហ្វេទឹកកក");
        product.setPrice(price);
        product.setTaxRate(0);
        product.setActive(active);
        product.setSellable(sellable);
        return product;
    }

    private QrPublicDtos.OrderItemRequest item(long productId, int qty) {
        QrPublicDtos.OrderItemRequest item = new QrPublicDtos.OrderItemRequest();
        item.setProductId(productId);
        item.setQuantity(BigDecimal.valueOf(qty));
        return item;
    }

    private QrPublicDtos.QrOrderSubmitRequest request(String token, String roundId, QrPublicDtos.OrderItemRequest... items) {
        QrPublicDtos.QrOrderSubmitRequest request = new QrPublicDtos.QrOrderSubmitRequest();
        request.setTableToken(token);
        request.setRoundId(roundId);
        request.setItems(List.of(items));
        return request;
    }

    @Test
    void resolveTable_unknownToken_throws() {
        when(tableRepository.findByQrToken("bad-token")).thenReturn(Optional.empty());
        assertThrows(ApiException.class, () -> qrOrderService.resolveTable("bad-token"));
    }

    @Test
    void resolveTable_inactiveTable_throws() {
        when(tableRepository.findByQrToken("tok")).thenReturn(Optional.of(table("tok", "AVAILABLE", false)));
        assertThrows(ApiException.class, () -> qrOrderService.resolveTable("tok"));
    }

    @Test
    void resolveTable_outOfOrder_reportsCannotOrder() {
        when(tableRepository.findByQrToken("tok")).thenReturn(Optional.of(table("tok", "OUT_OF_ORDER", true)));
        QrPublicDtos.TableInfoResponse response = qrOrderService.resolveTable("tok");
        assertFalse(response.isCanOrder());
    }

    @Test
    void resolveTable_available_reportsCanOrderAndBusinessInfo() {
        when(tableRepository.findByQrToken("tok")).thenReturn(Optional.of(table("tok", "AVAILABLE", true)));
        QrPublicDtos.TableInfoResponse response = qrOrderService.resolveTable("tok");
        assertTrue(response.isCanOrder());
        assertEquals("KAKASHI", response.getBusinessName());
        assertEquals("៛", response.getCurrencySymbol());
    }

    @Test
    void submitOrder_createsNewHoldSale_whenNoneOpenForTable() {
        RestaurantTable table = table("tok", "AVAILABLE", true);
        when(tableRepository.findByQrToken("tok")).thenReturn(Optional.of(table));
        when(ticketOperationLogRepository.findFirstByActionAndIdempotencyKeyOrderByIdDesc(any(), any()))
                .thenReturn(Optional.empty());
        when(productRepository.findById(1L)).thenReturn(Optional.of(product(1L, BigDecimal.valueOf(7000), true, true)));

        QrPublicDtos.QrOrderResponse response = qrOrderService.submitOrder(request("tok", "round-1", item(1L, 2)));

        assertTrue(response.isCreated());
        assertEquals(2, response.getItemCount());
        assertEquals(0, BigDecimal.valueOf(14000).compareTo(response.getGrandTotal()));
        assertEquals("OCCUPIED", table.getStatus());
        verify(broadcastService).broadcast(eq("NEW_QR_ORDER"), any(Sale.class), eq(2));
        // New event infrastructure: NEW_ORDER fires alongside the legacy
        // NEW_QR_ORDER event, only when a new Sale was actually created.
        verify(broadcastService).broadcast(eq("NEW_ORDER"), any(Sale.class), eq(2));
        verify(ticketOperationLogRepository).save(any(TicketOperationLog.class));
        // A fresh QR order joins (or opens) the table's dining session —
        // no staff actor for an anonymous customer order.
        verify(diningSessionService).getOrOpenActiveSession(eq(table), isNull());
    }

    @Test
    void submitOrder_secondSubmissionForSameTable_alwaysCreatesItsOwnSale() {
        RestaurantTable table = table("tok", "OCCUPIED", true);

        when(tableRepository.findByQrToken("tok")).thenReturn(Optional.of(table));
        when(ticketOperationLogRepository.findFirstByActionAndIdempotencyKeyOrderByIdDesc(any(), any()))
                .thenReturn(Optional.empty());
        when(productRepository.findById(2L)).thenReturn(Optional.of(product(2L, BigDecimal.valueOf(5000), true, true)));

        QrPublicDtos.QrOrderResponse response = qrOrderService.submitOrder(request("tok", "round-2", item(2L, 1)));

        // Every submission is its own new order now — never appended onto
        // a still-pending prior one (see QrOrderService#applyOrder's doc
        // comment).
        assertTrue(response.isCreated());
        assertEquals(1, response.getItemCount());
        assertEquals(0, BigDecimal.valueOf(5000).compareTo(response.getGrandTotal()));
        verify(broadcastService).broadcast(eq("NEW_QR_ORDER"), any(Sale.class), eq(1));
        verify(broadcastService).broadcast(eq("NEW_ORDER"), any(Sale.class), eq(1));
        // Table already OCCUPIED — status save only happens on the
        // AVAILABLE -> OCCUPIED transition.
        verify(tableRepository, never()).save(any());
        // Every submission joins (or opens) the table's session fresh —
        // it never skips this to reuse a previous Sale's session.
        verify(diningSessionService).getOrOpenActiveSession(eq(table), isNull());
    }

    @Test
    void submitOrder_duplicateRoundId_replaysWithoutCreatingDuplicateSale() {
        RestaurantTable table = table("tok", "AVAILABLE", true);
        Sale priorSale = new Sale();
        priorSale.setId(700L);
        priorSale.setSaleNumber("TKT-2026-00700");
        priorSale.setTable(table);
        priorSale.setGrandTotal(BigDecimal.valueOf(7000));
        priorSale.setLines(new ArrayList<>());
        TicketOperationLog log = new TicketOperationLog();
        log.setTicket(priorSale);

        when(tableRepository.findByQrToken("tok")).thenReturn(Optional.of(table));
        when(ticketOperationLogRepository.findFirstByActionAndIdempotencyKeyOrderByIdDesc("QR_ORDER_SUBMIT", "dup"))
                .thenReturn(Optional.of(log));

        QrPublicDtos.QrOrderResponse response = qrOrderService.submitOrder(request("tok", "dup", item(1L, 2)));

        assertEquals(700L, response.getSaleId());
        verify(saleRepository, never()).save(any());
        verify(broadcastService, never()).broadcast(any(), any(), anyInt());
    }

    @Test
    void submitOrder_unavailableProduct_rejected() {
        when(tableRepository.findByQrToken("tok")).thenReturn(Optional.of(table("tok", "AVAILABLE", true)));
        when(ticketOperationLogRepository.findFirstByActionAndIdempotencyKeyOrderByIdDesc(any(), any()))
                .thenReturn(Optional.empty());
        when(productRepository.findById(1L)).thenReturn(Optional.of(product(1L, BigDecimal.TEN, false, true)));

        assertThrows(ApiException.class, () -> qrOrderService.submitOrder(request("tok", "round-3", item(1L, 1))));
        verify(broadcastService, never()).broadcast(any(), any(), anyInt());
    }

    @Test
    void submitOrder_missingRequiredModifier_rejected() {
        ModifierGroup requiredGroup = new ModifierGroup();
        requiredGroup.setId(9L);
        requiredGroup.setNameEn("Size");
        requiredGroup.setRequired(true);
        requiredGroup.setMultiSelect(false);
        requiredGroup.setActive(true);
        ModifierOption option = new ModifierOption();
        option.setId(90L);
        option.setNameEn("Large");
        option.setPriceDelta(BigDecimal.ZERO);
        option.setActive(true);
        requiredGroup.setOptions(List.of(option));

        Product productWithModifier = product(1L, BigDecimal.valueOf(7000), true, true);
        productWithModifier.setModifierGroups(new ArrayList<>(List.of(requiredGroup)));

        when(tableRepository.findByQrToken("tok")).thenReturn(Optional.of(table("tok", "AVAILABLE", true)));
        when(ticketOperationLogRepository.findFirstByActionAndIdempotencyKeyOrderByIdDesc(any(), any()))
                .thenReturn(Optional.empty());
        when(productRepository.findById(1L)).thenReturn(Optional.of(productWithModifier));

        ApiException ex = assertThrows(ApiException.class,
                () -> qrOrderService.submitOrder(request("tok", "round-4", item(1L, 1))));
        assertTrue(ex.getMessage().contains("Size"));
    }

    @Test
    void submitOrder_multipleSelectionsOnSingleSelectGroup_rejected() {
        ModifierGroup group = new ModifierGroup();
        group.setId(9L);
        group.setNameEn("Sugar");
        group.setRequired(false);
        group.setMultiSelect(false);
        group.setActive(true);
        ModifierOption optionA = new ModifierOption();
        optionA.setId(91L);
        optionA.setNameEn("50%");
        optionA.setPriceDelta(BigDecimal.ZERO);
        optionA.setActive(true);
        ModifierOption optionB = new ModifierOption();
        optionB.setId(92L);
        optionB.setNameEn("100%");
        optionB.setPriceDelta(BigDecimal.ZERO);
        optionB.setActive(true);
        group.setOptions(List.of(optionA, optionB));

        Product productWithModifier = product(1L, BigDecimal.valueOf(7000), true, true);
        productWithModifier.setModifierGroups(new ArrayList<>(List.of(group)));

        when(tableRepository.findByQrToken("tok")).thenReturn(Optional.of(table("tok", "AVAILABLE", true)));
        when(ticketOperationLogRepository.findFirstByActionAndIdempotencyKeyOrderByIdDesc(any(), any()))
                .thenReturn(Optional.empty());
        when(productRepository.findById(1L)).thenReturn(Optional.of(productWithModifier));

        QrPublicDtos.OrderItemRequest badItem = item(1L, 1);
        QrPublicDtos.ModifierSelectionRequest selA = new QrPublicDtos.ModifierSelectionRequest();
        selA.setGroupId(9L);
        selA.setOptionId(91L);
        QrPublicDtos.ModifierSelectionRequest selB = new QrPublicDtos.ModifierSelectionRequest();
        selB.setGroupId(9L);
        selB.setOptionId(92L);
        badItem.setModifierSelections(List.of(selA, selB));

        assertThrows(ApiException.class, () -> qrOrderService.submitOrder(request("tok", "round-5", badItem)));
    }

    @Test
    void submitOrder_outOfOrderTable_rejected() {
        when(tableRepository.findByQrToken("tok")).thenReturn(Optional.of(table("tok", "OUT_OF_ORDER", true)));
        assertThrows(ApiException.class, () -> qrOrderService.submitOrder(request("tok", "round-6", item(1L, 1))));
    }

    @Test
    void submitOrder_reservedTable_rejected() {
        when(tableRepository.findByQrToken("tok")).thenReturn(Optional.of(table("tok", "RESERVED", true)));
        assertThrows(ApiException.class, () -> qrOrderService.submitOrder(request("tok", "round-6b", item(1L, 1))));
    }

    @Test
    void submitOrder_insufficientStock_rejectedBeforePersisting() {
        when(tableRepository.findByQrToken("tok")).thenReturn(Optional.of(table("tok", "AVAILABLE", true)));
        when(ticketOperationLogRepository.findFirstByActionAndIdempotencyKeyOrderByIdDesc(any(), any()))
                .thenReturn(Optional.empty());
        when(productRepository.findById(1L)).thenReturn(Optional.of(product(1L, BigDecimal.valueOf(7000), true, true)));
        doThrow(new ApiException("Insufficient stock for Iced Coffee. Available: 0, requested: 5"))
                .when(saleService).validateStockAvailableConsideringOpenOrders(any(Sale.class));

        ApiException ex = assertThrows(ApiException.class,
                () -> qrOrderService.submitOrder(request("tok", "round-7", item(1L, 5))));
        assertTrue(ex.getMessage().contains("Insufficient stock"));
        verify(saleRepository, never()).save(any());
        verify(broadcastService, never()).broadcast(any(), any(), anyInt());
    }

    @Test
    void submitOrder_sufficientStock_validatesThenPersists() {
        RestaurantTable table = table("tok", "AVAILABLE", true);
        when(tableRepository.findByQrToken("tok")).thenReturn(Optional.of(table));
        when(ticketOperationLogRepository.findFirstByActionAndIdempotencyKeyOrderByIdDesc(any(), any()))
                .thenReturn(Optional.empty());
        when(productRepository.findById(1L)).thenReturn(Optional.of(product(1L, BigDecimal.valueOf(7000), true, true)));

        QrPublicDtos.QrOrderResponse response = qrOrderService.submitOrder(request("tok", "round-8", item(1L, 1)));

        assertTrue(response.isCreated());
        verify(saleService).validateStockAvailableConsideringOpenOrders(any(Sale.class));
        verify(saleRepository, atLeastOnce()).save(any(Sale.class));
    }

    @Test
    void listProducts_reusesProductServiceStockComputation() {
        ProductDtos.ProductResponse dto = new ProductDtos.ProductResponse();
        dto.setId(1L);
        dto.setCategoryId(2L);
        dto.setNameEn("Iced Coffee");
        dto.setNameKm("កាហ្វេទឹកកក");
        dto.setPrice(BigDecimal.valueOf(7000));
        dto.setTrackInventory(true);
        dto.setAvailableSaleQty(BigDecimal.valueOf(3));
        dto.setOutOfStock(false);
        dto.setLowStock(true);
        when(productService.posCatalog(null, null, null, null, null)).thenReturn(List.of(dto));
        when(productRepository.findAllById(List.of(1L)))
                .thenReturn(List.of(product(1L, BigDecimal.valueOf(7000), true, true)));

        List<QrPublicDtos.ProductResponse> products = qrOrderService.listProducts();

        assertEquals(1, products.size());
        QrPublicDtos.ProductResponse response = products.get(0);
        assertTrue(response.isTrackInventory());
        assertEquals(0, BigDecimal.valueOf(3).compareTo(response.getAvailableSaleQty()));
        assertFalse(response.isOutOfStock());
        assertTrue(response.isLowStock());
    }
}
