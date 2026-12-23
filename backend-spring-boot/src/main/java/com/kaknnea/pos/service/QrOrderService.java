package com.kaknnea.pos.service;

import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.kaknnea.pos.domain.Category;
import com.kaknnea.pos.domain.ModifierGroup;
import com.kaknnea.pos.domain.ModifierOption;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.RestaurantTable;
import com.kaknnea.pos.domain.Sale;
import com.kaknnea.pos.domain.SaleLine;
import com.kaknnea.pos.domain.StoreType;
import com.kaknnea.pos.domain.TicketOperationLog;
import com.kaknnea.pos.dto.HeldTicketDtos;
import com.kaknnea.pos.dto.ProductDtos;
import com.kaknnea.pos.dto.QrPublicDtos;
import com.kaknnea.pos.dto.SettingsDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.CategoryRepository;
import com.kaknnea.pos.repository.ProductRepository;
import com.kaknnea.pos.repository.SaleRepository;
import com.kaknnea.pos.repository.TableRepository;
import com.kaknnea.pos.repository.TicketOperationLogRepository;
import com.kaknnea.pos.util.DocumentNumberUtil;
import com.kaknnea.pos.util.TaxCalculator;
import java.math.BigDecimal;
import java.math.RoundingMode;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Objects;
import java.util.Set;
import java.util.stream.Collectors;
import org.springframework.dao.OptimisticLockingFailureException;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

/**
 * Business logic behind the public QR customer-ordering API. Deliberately
 * mirrors HeldTicketService's shape (find-or-create an open Sale, sync
 * lines, recalc via TaxCalculator, log the operation) rather than
 * introducing a parallel order model — a submitted QR order IS a normal
 * held ticket (status HOLD, orderSource CUSTOMER) so the existing POS
 * open-ticket screen shows it with zero changes to that pipeline.
 */
@Service
public class QrOrderService {
    private static final String QR_ORDER_ACTION = "QR_ORDER_SUBMIT";
    private static final Set<String> TABLE_CANNOT_ORDER_STATUSES = Set.of("OUT_OF_ORDER", "RESERVED");

    private final TableRepository tableRepository;

    /** For the notice that an order arrived for a table with no store. Optional so plain unit tests can build the service. */
    /** Per-store document numbers (optional so plain unit tests can build the service). */
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private DocumentNumberService documentNumbers;
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private PolicyGate policyGate;
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private FeatureModuleService featureModuleService;
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private org.springframework.transaction.PlatformTransactionManager transactionManager;
    private final SaleRepository saleRepository;
    private final ProductRepository productRepository;
    private final CategoryRepository categoryRepository;
    private final TicketOperationLogRepository ticketOperationLogRepository;
    private final SettingsService settingsService;
    private final QrOrderBroadcastService broadcastService;
    private final ProductService productService;
    private final SaleService saleService;
    private final DiningSessionService diningSessionService;
    private final ObjectMapper objectMapper;

    public QrOrderService(TableRepository tableRepository,
            SaleRepository saleRepository,
            ProductRepository productRepository,
            CategoryRepository categoryRepository,
            TicketOperationLogRepository ticketOperationLogRepository,
            SettingsService settingsService,
            QrOrderBroadcastService broadcastService,
            ProductService productService,
            SaleService saleService,
            DiningSessionService diningSessionService,
            ObjectMapper objectMapper) {
        this.tableRepository = tableRepository;
        this.saleRepository = saleRepository;
        this.productRepository = productRepository;
        this.categoryRepository = categoryRepository;
        this.ticketOperationLogRepository = ticketOperationLogRepository;
        this.settingsService = settingsService;
        this.broadcastService = broadcastService;
        this.productService = productService;
        this.saleService = saleService;
        this.diningSessionService = diningSessionService;
        this.objectMapper = objectMapper;
    }

    @Transactional(readOnly = true)
    public QrPublicDtos.TableInfoResponse resolveTable(String token) {
        return toTableInfoResponse(requireTable(token));
    }

    @Transactional(readOnly = true)
    public List<QrPublicDtos.CategoryResponse> listCategories() {
        return listCategories(null);
    }

    @Transactional(readOnly = true)
    public List<QrPublicDtos.CategoryResponse> listCategories(String tableToken) {
        if (featureModuleService != null && !featureModuleService.isEnabled(FeatureModuleService.QR_MENU)) {
            throw new com.kaknnea.pos.exception.FeatureDisabledException("QR Menu module is not enabled.");
        }
        Long storeId = null;
        if (tableToken != null && !tableToken.isBlank()) {
            RestaurantTable table = requireTable(tableToken);
            StoreType storeType = resolveStoreType(table);
            if (!StoreFeaturePolicy.forType(storeType).qrMenu()) {
                throw new com.kaknnea.pos.exception.FeatureDisabledException("QR Menu is not enabled for this store.");
            }
            storeId = table.getStore() == null ? null : table.getStore().getId();
        }
        if (storeId == null) {
            return categoryRepository.findAll().stream()
                    .filter(Category::isActive)
                    .map(this::toCategoryResponse)
                    .toList();
        }
        Set<Long> storeCategoryIds = productService.posCatalog(storeId, null, null, null, null).stream()
                .map(ProductDtos.ProductResponse::getCategoryId)
                .filter(Objects::nonNull)
                .collect(Collectors.toSet());
        return categoryRepository.findAll().stream()
                .filter(Category::isActive)
                .filter(c -> storeCategoryIds.contains(c.getId()))
                .map(this::toCategoryResponse)
                .toList();
    }

    /** The whole menu — {@link #listProducts(Integer, Integer, String, Long)} with no paging or filters. */
    @Transactional(readOnly = true)
    public List<QrPublicDtos.ProductResponse> listProducts() {
        return listProducts(null, null, null, null);
    }

    /**
     * Builds the customer menu from two existing sources rather than
     * recomputing stock: {@link ProductService#posCatalog} already has the
     * exact trackInventory/availableSaleQty/outOfStock/lowStock math the POS
     * product grid uses, and the {@link Product} entities (for their
     * modifier groups, which posCatalog's DTO doesn't carry) are fetched
     * once in bulk rather than N+1.
     *
     * One page of it when {@code page}/{@code size} are given (the whole menu
     * when both are null), optionally narrowed by search term and category —
     * see {@link ProductService#posCatalog(Long, Integer, Integer, String, Long)}.
     */
    @Transactional(readOnly = true)
    public List<QrPublicDtos.ProductResponse> listProducts(Integer page, Integer size, String q, Long categoryId) {
        return listProducts(page, size, q, categoryId, null);
    }

    /**
     * {@link #listProducts(Integer, Integer, String, Long)} with the stock of the table's store: {@code tableToken} names the table, and
     * the availability (and the reserved count) is that table's store's, not the sum of all stores. No token, an unknown token, or a
     * table with no store: every store together, as before (an unknown token must not stop the menu loading).
     */
    @Transactional(readOnly = true)
    public List<QrPublicDtos.ProductResponse> listProducts(Integer page, Integer size, String q, Long categoryId, String tableToken) {
        if (featureModuleService != null && !featureModuleService.isEnabled(FeatureModuleService.QR_MENU)) {
            throw new com.kaknnea.pos.exception.FeatureDisabledException("QR Menu module is not enabled.");
        }
        Long storeId = null;
        if (tableToken != null && !tableToken.isBlank()) {
            RestaurantTable table = requireTable(tableToken);
            StoreType storeType = resolveStoreType(table);
            if (!StoreFeaturePolicy.forType(storeType).qrMenu()) {
                throw new com.kaknnea.pos.exception.FeatureDisabledException("QR Menu is not enabled for this store.");
            }
            storeId = table.getStore() == null ? null : table.getStore().getId();
        }
        List<ProductDtos.ProductResponse> catalog = productService.posCatalog(storeId, page, size, q, categoryId);
        List<Long> ids = catalog.stream().map(ProductDtos.ProductResponse::getId).toList();
        Map<Long, Product> productsById = productRepository.findAllById(ids).stream()
                .collect(Collectors.toMap(Product::getId, p -> p));
        return catalog.stream()
                .map(dto -> toProductResponse(dto, productsById.get(dto.getId())))
                .toList();
    }

    public QrPublicDtos.QrOrderResponse submitOrder(QrPublicDtos.QrOrderSubmitRequest request) {
        try {
            return runInTx(() -> submitOrderInTx(request));
        } catch (org.springframework.dao.DataIntegrityViolationException ex) {
            QrPublicDtos.QrOrderResponse raced = findRacedOrderInNewTx(request);
            if (raced != null) {
                return raced;
            }
            throw ex;
        } catch (OptimisticLockingFailureException ex) {
            // Two customers at the same table submitted within the same instant —
            // retry once in a clean transaction rather than reusing a dirty persistence context.
            try {
                return runInTx(() -> submitOrderInTx(request));
            } catch (org.springframework.dao.DataIntegrityViolationException dive) {
                QrPublicDtos.QrOrderResponse raced = findRacedOrderInNewTx(request);
                if (raced != null) {
                    return raced;
                }
                throw dive;
            }
        }
    }

    private QrPublicDtos.QrOrderResponse runInTx(java.util.function.Supplier<QrPublicDtos.QrOrderResponse> action) {
        if (transactionManager != null) {
            var tx = new org.springframework.transaction.support.TransactionTemplate(transactionManager);
            return tx.execute(status -> action.get());
        }
        return action.get();
    }

    private QrPublicDtos.QrOrderResponse findRacedOrderInNewTx(QrPublicDtos.QrOrderSubmitRequest request) {
        java.util.function.Supplier<QrPublicDtos.QrOrderResponse> lookup = () -> {
            RestaurantTable table = requireTable(request.getTableToken());
            TicketOperationLog replay = ticketOperationLogRepository
                    .findFirstByActionAndIdempotencyKeyOrderByIdDesc(QR_ORDER_ACTION, request.getRoundId())
                    .orElse(null);
            if (replay == null) {
                return null;
            }
            Sale replayTicket = replay.getTicket();
            if (replayTicket == null || replayTicket.getTable() == null
                    || !replayTicket.getTable().getId().equals(table.getId())) {
                throw new ApiException("Order reference conflict. Please retry.");
            }
            return toOrderResponse(replayTicket, false, 0);
        };
        if (transactionManager != null) {
            var tx = new org.springframework.transaction.support.TransactionTemplate(transactionManager);
            tx.setPropagationBehavior(org.springframework.transaction.TransactionDefinition.PROPAGATION_REQUIRES_NEW);
            tx.setReadOnly(true);
            return tx.execute(status -> lookup.get());
        }
        return lookup.get();
    }

    private QrPublicDtos.QrOrderResponse submitOrderInTx(QrPublicDtos.QrOrderSubmitRequest request) {
        RestaurantTable table = requireTable(request.getTableToken());
        assertTableCanOrder(table);

        TicketOperationLog replay = ticketOperationLogRepository
                .findFirstByActionAndIdempotencyKeyOrderByIdDesc(QR_ORDER_ACTION, request.getRoundId())
                .orElse(null);
        if (replay != null) {
            Sale replayTicket = replay.getTicket();
            if (replayTicket == null || replayTicket.getTable() == null
                    || !replayTicket.getTable().getId().equals(table.getId())) {
                throw new ApiException("Order reference conflict. Please retry.");
            }
            return toOrderResponse(replayTicket, false, 0);
        }

        return applyOrder(table, request);
    }

    @Transactional(readOnly = true)
    public QrPublicDtos.QrOrderStatusResponse getOrderStatus(Long saleId, String token) {
        RestaurantTable table = requireTable(token);
        Sale sale = saleRepository.findById(saleId)
                .orElseThrow(() -> new ApiException("Order not found"));
        if (sale.getTable() == null || !sale.getTable().getId().equals(table.getId())) {
            throw new ApiException("Order not found for this table");
        }
        QrPublicDtos.QrOrderStatusResponse response = new QrPublicDtos.QrOrderStatusResponse();
        response.setSaleId(sale.getId());
        response.setSaleNumber(defaultCode(sale));
        response.setTableNumber(table.getTableNumber());
        response.setStatus(mapCustomerStatus(sale));
        response.setItemCount(totalItemCount(sale));
        response.setGrandTotal(sale.getGrandTotal());
        response.setCurrency(settingsService.get().getCurrency());
        return response;
    }

    /**
     * Creates a brand-new Sale for this submission, appends its lines, and
     * saves — every QR submission gets its own Sale/ticket number, exactly
     * mirroring {@link WaiterOrderService#submitOrder}'s own
     * new-Sale-per-submission behavior. Still attached to the table's
     * shared open {@link com.kaknnea.pos.domain.DiningSession} via {@link
     * DiningSessionService#getOrOpenActiveSession} below, so the table's
     * session-level ticket identity never changes — only which Sale/TKT
     * each individual order lives on.
     *
     * <p>Previously this found-or-created one Sale per table, merging
     * consecutive still-pending rounds together until staff reviewed one
     * (see git history / {@link WaiterOrderService}'s doc comment, which
     * used to note the difference) — that also meant two different guests
     * at the same table who both submitted before either order was
     * reviewed would silently merge into one Sale, since an anonymous QR
     * order carries no per-customer/device identity (see {@link
     * Sale#getCreatedBy()} staying null here). Always starting a new Sale
     * removes that limitation along with the merge behavior.
     */
    private QrPublicDtos.QrOrderResponse applyOrder(RestaurantTable table, QrPublicDtos.QrOrderSubmitRequest request) {
        Sale sale = new Sale();
        sale.setStatus("HOLD");
        sale.setOrderSource("CUSTOMER");
        sale.setOrderMode("DINE_IN");
        sale.setTable(table);
        // The QR code belongs to a table and the table to a store: the order carries the table's store from the moment it arrives. A
        // table with no store keeps today's behaviour (the order has none until staff accept it) and the case is logged.
        sale.setStore(table.getStore());
        if (table.getStore() == null && policyGate != null) {
            policyGate.logNoticeDurably(PolicyGate.Rule.TABLE_WITHOUT_STORE, null, "QR order: table " + table.getTableNumber() + " has no store");
        }
        // No staff actor for an anonymous customer order — mirrors
        // Sale.createdBy staying null for QR self-orders (V118).
        sale.setDiningSession(diningSessionService.getOrOpenActiveSession(table, null));
        // Starts the accept/reject workflow — see Sale.acceptanceStatus
        // and SaleService#accept/#reject.
        sale.setAcceptanceStatus("SUBMITTED");
        sale.setSubtotal(BigDecimal.ZERO);
        sale.setDiscountAmount(BigDecimal.ZERO);
        sale.setTaxAmount(BigDecimal.ZERO);
        sale.setGrandTotal(BigDecimal.ZERO);
        sale.setTotalAmount(BigDecimal.ZERO);
        sale.setPaidAmount(BigDecimal.ZERO);
        sale.setChangeAmount(BigDecimal.ZERO);

        int addedItemCount = appendLines(sale, request.getItems(), request.getRoundId());

        // Rejects the whole submission (nothing saved yet) if a tracked
        // product's stock — after subtracting what every OTHER open Sale
        // already claims on it — can't cover this sale's total lines. This
        // is what stops two customers/terminals from both being allowed to
        // order the last unit of something at the same time.
        saleService.validateStockAvailableConsideringOpenOrders(sale);

        recalculateTotals(sale);

        Sale saved = saleRepository.save(sale);
        if (saved.getSaleNumber() == null || saved.getSaleNumber().isBlank()) {
            final Sale numbered = saved;
            saved.setSaleNumber(documentNumbers == null ? DocumentNumberUtil.heldTicketNumber(numbered)
                    : documentNumbers.saleNumber(numbered, () -> DocumentNumberUtil.heldTicketNumber(numbered)));
            saved = saleRepository.save(saved);
        }

        if ("AVAILABLE".equalsIgnoreCase(table.getStatus())) {
            table.setStatus("OCCUPIED");
            tableRepository.save(table);
        }

        logOperation(saved, request.getRoundId());
        broadcastService.broadcast("NEW_QR_ORDER", saved, addedItemCount);
        // General "a new order arrived" event, alongside the QR-specific
        // one above (kept for backward compat with the already-shipped
        // Flutter POS client) — see QrOrderBroadcastService's doc comment.
        broadcastService.broadcast("NEW_ORDER", saved, addedItemCount);

        return toOrderResponse(saved, true, addedItemCount);
    }

    /**
     * Package-private (not {@code private}) so {@link WaiterOrderService}
     * can reuse this exact product/modifier resolution and pricing logic
     * for staff-submitted orders, rather than duplicating it — a waiter's
     * device sends the same "productId + quantity + modifier selections"
     * shape a customer's QR menu does (see {@code WaiterOrderDtos}), and
     * these rules must not be able to drift between the two submission
     * paths.
     */
    int appendLines(Sale sale, List<QrPublicDtos.OrderItemRequest> items, String roundId) {
        int totalQty = 0;
        // Read once per submission: every new line is stamped with the Global
        // Tax switch as it is right now (lines already on the sale keep the
        // rate they were stamped with) — see TaxCalculator#stampFromProduct.
        TaxCalculator.TaxContext taxContext = settingsService.currentTaxContext();
        sale.setGlobalTaxEnabled(taxContext.mode() != TaxCalculator.TaxMode.NONE);
        sale.setTaxMode(taxContext.mode().name());
        for (QrPublicDtos.OrderItemRequest item : items) {
            if (item.getQuantity() == null || item.getQuantity().compareTo(BigDecimal.ZERO) <= 0) {
                throw new ApiException("Quantity must be greater than zero");
            }
            Product product = productRepository.findById(item.getProductId())
                    .orElseThrow(() -> new ApiException("Product not found"));
            if (!product.isActive() || !product.isSellable()) {
                throw new ApiException(product.getNameEn() + " is currently unavailable");
            }

            ModifierResolution modifiers = resolveModifiers(product, item.getModifierSelections());

            SaleLine line = new SaleLine();
            line.setSale(sale);
            line.setProduct(product);
            line.setQuantity(item.getQuantity());
            BigDecimal unitPrice = product.getPrice().add(modifiers.priceDelta());
            if (unitPrice.compareTo(BigDecimal.ZERO) < 0) {
                throw new ApiException("Invalid price configuration for " + product.getNameEn());
            }
            line.setUnitPrice(unitPrice);
            TaxCalculator.stampFromProduct(line, product, taxContext);
            line.setLineDiscount(BigDecimal.ZERO);
            line.setLineNote(item.getNote());
            line.setModifierSummary(buildModifierSummary(modifiers.selections()));
            line.setModifierData(toJson(modifiers.selections()));
            line.setLineTotal(unitPrice.multiply(item.getQuantity()));
            line.setRoundId(roundId);
            sale.getLines().add(line);

            totalQty += item.getQuantity().setScale(0, RoundingMode.HALF_UP).intValue();
        }
        return totalQty;
    }

    /**
     * Enforces what the POS UI already enforces by construction but a raw
     * HTTP client could bypass: every required modifier group must have a
     * selection, single-select groups can't have more than one, and every
     * selected option must actually belong to one of this product's groups.
     */
    private ModifierResolution resolveModifiers(Product product, List<QrPublicDtos.ModifierSelectionRequest> selections) {
        List<HeldTicketDtos.SelectedModifierPayload> resolved = new ArrayList<>();
        BigDecimal priceDelta = BigDecimal.ZERO;

        if (selections != null) {
            Set<String> seenSelections = new java.util.HashSet<>();
            for (QrPublicDtos.ModifierSelectionRequest selection : selections) {
                ModifierGroup group = product.getModifierGroups().stream()
                        .filter(g -> g.isActive() && g.getId().equals(selection.getGroupId()))
                        .findFirst()
                        .orElseThrow(() -> new ApiException(
                                "Invalid modifier selection for " + product.getNameEn()));
                ModifierOption option = group.getOptions().stream()
                        .filter(o -> o.getId().equals(selection.getOptionId()) && o.isActive())
                        .findFirst()
                        .orElseThrow(() -> new ApiException(
                                "Invalid modifier option for " + product.getNameEn()));
                String pairKey = group.getId() + ":" + option.getId();
                if (!seenSelections.add(pairKey)) {
                    throw new ApiException("Duplicate modifier option for " + product.getNameEn());
                }

                HeldTicketDtos.SelectedModifierPayload payload = new HeldTicketDtos.SelectedModifierPayload();
                payload.setGroupId(group.getId());
                payload.setGroupName(group.getNameEn());
                payload.setOptionId(option.getId());
                payload.setOptionName(option.getNameEn());
                payload.setPriceDelta(option.getPriceDelta());
                resolved.add(payload);
                priceDelta = priceDelta.add(option.getPriceDelta());
            }
        }

        for (ModifierGroup group : product.getModifierGroups()) {
            if (!group.isActive()) {
                continue;
            }
            long selectedCount = resolved.stream().filter(r -> r.getGroupId().equals(group.getId())).count();
            if (group.isRequired() && selectedCount == 0) {
                throw new ApiException("\"" + group.getNameEn() + "\" is required for " + product.getNameEn());
            }
            if (!group.isMultiSelect() && selectedCount > 1) {
                throw new ApiException("\"" + group.getNameEn() + "\" allows only one selection");
            }
        }

        return new ModifierResolution(resolved, priceDelta);
    }

    /**
     * Mirrors HeldTicketService.recalculateTotals — same convention
     * (lineTotal already net, TaxCalculator per line). Package-private —
     * see {@link #appendLines}'s doc comment; also reused by
     * {@link WaiterOrderService}.
     */
    void recalculateTotals(Sale sale) {
        BigDecimal subtotal = sale.getLines().stream()
                .map(SaleLine::getLineTotal)
                .reduce(BigDecimal.ZERO, BigDecimal::add)
                .setScale(2, RoundingMode.HALF_UP);
        boolean inclusive = settingsService.currentTaxContext().inclusive();
        BigDecimal tax = TaxCalculator.applyLineTaxes(sale.getLines(), BigDecimal.ZERO, inclusive);
        BigDecimal grandTotal = (inclusive ? subtotal : subtotal.add(tax)).setScale(2, RoundingMode.HALF_UP);

        sale.setSubtotal(subtotal);
        sale.setDiscountAmount(BigDecimal.ZERO);
        sale.setTaxAmount(tax);
        sale.setTaxRate(TaxCalculator.blendedTaxRate(subtotal, tax));
        sale.setGrandTotal(grandTotal);
        sale.setTotalAmount(grandTotal);
        if (sale.getPaidAmount() == null) {
            sale.setPaidAmount(BigDecimal.ZERO);
        }
        if (sale.getChangeAmount() == null) {
            sale.setChangeAmount(BigDecimal.ZERO);
        }
    }

    private RestaurantTable requireTable(String token) {
        if (featureModuleService != null && !featureModuleService.isEnabled(FeatureModuleService.QR_MENU)) {
            throw new com.kaknnea.pos.exception.FeatureDisabledException("QR Menu module is not enabled.");
        }
        if (token == null || token.isBlank()) {
            throw new ApiException("Invalid table QR code");
        }
        RestaurantTable table = tableRepository.findByQrToken(token.trim())
                .orElseThrow(() -> new ApiException("Table not found. Please rescan the QR code."));
        if (!Boolean.TRUE.equals(table.getIsActive())) {
            throw new ApiException("This table is currently inactive.");
        }
        return table;
    }

    private StoreType resolveStoreType(RestaurantTable table) {
        if (table.getStore() == null || table.getStore().getStoreType() == null) {
            return StoreType.RESTAURANT;
        }
        return table.getStore().getStoreType();
    }

    private void assertTableCanOrder(RestaurantTable table) {
        if (!StoreFeaturePolicy.forType(resolveStoreType(table)).qrMenu()) {
            throw new ApiException("QR ordering is not enabled for this store type.");
        }
        String status = table.getStatus() == null ? "" : table.getStatus().toUpperCase(Locale.ROOT);
        if (TABLE_CANNOT_ORDER_STATUSES.contains(status)) {
            throw new ApiException("This table is not accepting orders right now.");
        }
    }

    private QrPublicDtos.TableInfoResponse toTableInfoResponse(RestaurantTable table) {
        SettingsDtos.SettingsResponse settings = settingsService.get();
        StoreType storeType = resolveStoreType(table);
        QrPublicDtos.TableInfoResponse response = new QrPublicDtos.TableInfoResponse();
        response.setTableId(table.getId());
        response.setStoreId(table.getStore() == null ? null : table.getStore().getId());
        response.setStoreName(table.getStore() == null ? null : table.getStore().getName());
        response.setStoreType(storeType.name());
        response.setTableNumber(table.getTableNumber());
        response.setDisplayName(table.getDisplayName());
        response.setSection(table.getSection());
        response.setStatus(table.getStatus());
        response.setCanOrder(Boolean.TRUE.equals(table.getIsActive())
                && StoreFeaturePolicy.forType(storeType).qrMenu()
                && !TABLE_CANNOT_ORDER_STATUSES.contains(
                        table.getStatus() == null ? "" : table.getStatus().toUpperCase(Locale.ROOT)));
        response.setBusinessName(settings.getBusinessName());
        response.setLogoUrl(settings.getLogoUrl());
        response.setCurrencyCode(settings.getCurrency());
        response.setCurrencySymbol(com.kaknnea.pos.util.MoneyFormatter.symbol(settings.getCurrency()));
        response.setTaxInclusive(settings.isTaxInclusive());
        return response;
    }

    private QrPublicDtos.CategoryResponse toCategoryResponse(Category category) {
        QrPublicDtos.CategoryResponse response = new QrPublicDtos.CategoryResponse();
        response.setId(category.getId());
        response.setNameEn(category.getNameEn());
        response.setNameKm(category.getNameKm());
        return response;
    }

    private QrPublicDtos.ProductResponse toProductResponse(ProductDtos.ProductResponse dto, Product entity) {
        QrPublicDtos.ProductResponse response = new QrPublicDtos.ProductResponse();
        response.setId(dto.getId());
        response.setCategoryId(dto.getCategoryId());
        response.setNameEn(dto.getNameEn());
        response.setNameKm(dto.getNameKm());
        response.setDescription(dto.getDescription());
        response.setImageUrl(dto.getImageUrl());
        response.setPrice(dto.getPrice());
        response.setEffectiveTaxRate(dto.getEffectiveTaxRate());
        response.setTrackInventory(dto.isTrackInventory());
        response.setAvailableSaleQty(dto.getAvailableSaleQty());
        response.setOutOfStock(dto.isOutOfStock());
        response.setLowStock(dto.isLowStock());
        response.setModifierGroups(entity == null ? List.of() : entity.getModifierGroups().stream()
                .filter(ModifierGroup::isActive)
                .sorted((a, b) -> Integer.compare(a.getDisplayOrder(), b.getDisplayOrder()))
                .map(this::toModifierGroupResponse)
                .toList());
        return response;
    }

    private QrPublicDtos.ModifierGroupResponse toModifierGroupResponse(ModifierGroup group) {
        QrPublicDtos.ModifierGroupResponse response = new QrPublicDtos.ModifierGroupResponse();
        response.setId(group.getId());
        response.setNameEn(group.getNameEn());
        response.setNameKm(group.getNameKm());
        response.setRequired(group.isRequired());
        response.setMultiSelect(group.isMultiSelect());
        response.setOptions(group.getOptions().stream()
                .filter(ModifierOption::isActive)
                .sorted((a, b) -> Integer.compare(a.getDisplayOrder(), b.getDisplayOrder()))
                .map(this::toModifierOptionResponse)
                .toList());
        return response;
    }

    private QrPublicDtos.ModifierOptionResponse toModifierOptionResponse(ModifierOption option) {
        QrPublicDtos.ModifierOptionResponse response = new QrPublicDtos.ModifierOptionResponse();
        response.setId(option.getId());
        response.setNameEn(option.getNameEn());
        response.setNameKm(option.getNameKm());
        response.setPriceDelta(option.getPriceDelta());
        return response;
    }

    private QrPublicDtos.QrOrderResponse toOrderResponse(Sale sale, boolean created, int addedItemCount) {
        QrPublicDtos.QrOrderResponse response = new QrPublicDtos.QrOrderResponse();
        response.setSaleId(sale.getId());
        response.setSaleNumber(defaultCode(sale));
        response.setTableNumber(sale.getTable() == null ? null : sale.getTable().getTableNumber());
        response.setItemCount(totalItemCount(sale));
        response.setGrandTotal(sale.getGrandTotal());
        response.setCurrency(settingsService.get().getCurrency());
        response.setCreated(created);
        return response;
    }

    private int totalItemCount(Sale sale) {
        return sale.getLines().stream()
                .mapToInt(l -> l.getQuantity().setScale(0, RoundingMode.HALF_UP).intValue())
                .sum();
    }

    private String defaultCode(Sale sale) {
        if (sale.getSaleNumber() != null && !sale.getSaleNumber().isBlank()) {
            return sale.getSaleNumber();
        }
        return DocumentNumberUtil.heldTicketNumber(sale);
    }

    private String buildModifierSummary(List<HeldTicketDtos.SelectedModifierPayload> selections) {
        if (selections == null || selections.isEmpty()) {
            return null;
        }
        Map<String, List<String>> byGroup = new LinkedHashMap<>();
        for (HeldTicketDtos.SelectedModifierPayload selection : selections) {
            byGroup.computeIfAbsent(selection.getGroupName(), key -> new ArrayList<>())
                    .add(selection.getOptionName());
        }
        return byGroup.entrySet().stream()
                .map(entry -> entry.getKey() + ": " + String.join(", ", entry.getValue()))
                .collect(Collectors.joining(", "));
    }

    private String toJson(List<HeldTicketDtos.SelectedModifierPayload> selections) {
        if (selections == null || selections.isEmpty()) {
            return null;
        }
        try {
            return objectMapper.writeValueAsString(selections);
        } catch (JsonProcessingException e) {
            return null;
        }
    }

    private void logOperation(Sale sale, String roundId) {
        TicketOperationLog op = new TicketOperationLog();
        op.setTicket(sale);
        op.setAction(QR_ORDER_ACTION);
        op.setIdempotencyKey(roundId);
        op.setActor(null);
        op.setPayloadJson("{\"saleId\":" + sale.getId() + "}");
        ticketOperationLogRepository.save(op);
    }

    /**
     * REJECTED takes priority over {@code sale.status}-based mapping: a
     * rejected order's status stays whatever it already was (e.g. HOLD —
     * see Sale.acceptanceStatus's doc comment), so without this check it
     * would otherwise fall through to "SENT" and poll forever from the
     * customer's side. See QrOrderBroadcastService#broadcastOrderRejected
     * for the live-side (POS/Waiter) counterpart of this same signal.
     */
    private String mapCustomerStatus(Sale sale) {
        if ("REJECTED".equalsIgnoreCase(sale.getAcceptanceStatus())) {
            return "REJECTED";
        }
        String saleStatus = sale.getStatus();
        if (saleStatus == null) {
            return "SENT";
        }
        return switch (saleStatus.toUpperCase(Locale.ROOT)) {
            case "PAID", "CREDIT" -> "COMPLETED";
            case "VOID", "REFUNDED" -> "CANCELLED";
            default -> "SENT";
        };
    }

    private record ModifierResolution(List<HeldTicketDtos.SelectedModifierPayload> selections, BigDecimal priceDelta) {
    }
}
