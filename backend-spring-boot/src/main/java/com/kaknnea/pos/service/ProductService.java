package com.kaknnea.pos.service;

import com.kaknnea.pos.domain.Category;
import com.kaknnea.pos.domain.ModifierGroup;
import com.kaknnea.pos.domain.ModifierOption;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.ProductBundleComponent;
import com.kaknnea.pos.domain.ProductImage;
import com.kaknnea.pos.domain.ProductUnitConversion;
import com.kaknnea.pos.domain.PriceList;
import com.kaknnea.pos.domain.PriceListItem;
import com.kaknnea.pos.domain.StockItem;
import com.kaknnea.pos.domain.StockMovement;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.ProductionRecipe;
import com.kaknnea.pos.domain.ProductionRecipeLine;
import com.kaknnea.pos.domain.Unit;
import com.kaknnea.pos.dto.ProductConversionDtos;
import com.kaknnea.pos.dto.ProductDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.mapper.ProductMapper;
import com.kaknnea.pos.repository.BusinessSettingsRepository;
import com.kaknnea.pos.repository.CartItemRepository;
import com.kaknnea.pos.repository.CategoryRepository;
import com.kaknnea.pos.repository.GoodsReceiptRepository;
import com.kaknnea.pos.repository.InventorySnapshotRepository;
import com.kaknnea.pos.repository.ProductUnitConversionRepository;
import com.kaknnea.pos.repository.ProductBundleComponentRepository;
import com.kaknnea.pos.repository.PriceListRepository;
import com.kaknnea.pos.repository.ProductRepository;
import com.kaknnea.pos.repository.ProductionRecipeRepository;
import com.kaknnea.pos.repository.PurchaseRepository;
import com.kaknnea.pos.repository.SaleRepository;
import com.kaknnea.pos.repository.StockItemRepository;
import com.kaknnea.pos.repository.StockMovementRepository;
import com.kaknnea.pos.repository.StockTransferRepository;
import com.kaknnea.pos.repository.StoreRepository;
import com.kaknnea.pos.repository.SupplierInvoiceRepository;
import com.kaknnea.pos.repository.UnitRepository;
import com.kaknnea.pos.repository.UserRepository;
import com.kaknnea.pos.util.SecurityUtil;
import com.kaknnea.pos.util.TaxCalculator;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.PageRequest;
import org.springframework.data.domain.Pageable;
import org.springframework.data.domain.Sort;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import jakarta.persistence.EntityManager;
import jakarta.persistence.PersistenceContext;
import java.math.BigDecimal;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Objects;
import java.util.concurrent.atomic.AtomicInteger;

@Service
public class ProductService {
        // Same alphabet/collision-retry shape as TableService's QR-token
        // generator — unambiguous characters only (no 0/O/1/I/l), unique
        // checked against the DB (existsBySku/existsByBarcode) since this
        // app has no clean 400 path for a raw unique-constraint violation
        // (see GlobalExceptionHandler — no DataIntegrityViolationException
        // handler), so a collision must never be allowed to reach save().
        private static final String SKU_ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";
        private static final int SKU_RANDOM_LENGTH = 6;

        /** Page size for {@link #posCatalog(Long, Integer, Integer)} when the caller sends a page but no size. */
        private static final int POS_CATALOG_DEFAULT_PAGE_SIZE = 20;
        /**
         * Upper bound for one POS catalog page. Generous on purpose: the POS grid
         * re-fetches everything it has scrolled through in ONE request when the
         * catalog changes, so this must comfortably exceed a few screens of items.
         */
        private static final int POS_CATALOG_MAX_PAGE_SIZE = 500;
        private static final java.security.SecureRandom GENERATOR_RANDOM = new java.security.SecureRandom();

        private final ProductRepository productRepository;
        private final CategoryRepository categoryRepository;
        private final ProductMapper productMapper;
        private final AuditService auditService;
        private final UserRepository userRepository;
        private final StockItemRepository stockItemRepository;
        private final UnitRepository unitRepository;
        private final ProductUnitConversionRepository conversionRepository;
        private final ProductBundleComponentRepository bundleComponentRepository;
        private final PriceListRepository priceListRepository;
        private final ProductionRecipeRepository productionRecipeRepository;
        private final StockMovementRepository stockMovementRepository;
        private final PurchaseRepository purchaseRepository;
        private final SaleRepository saleRepository;
        private final GoodsReceiptRepository goodsReceiptRepository;
        private final SupplierInvoiceRepository supplierInvoiceRepository;
        private final StockTransferRepository stockTransferRepository;
        private final InventorySnapshotRepository inventorySnapshotRepository;
        private final StoreRepository storeRepository;
        private final CartItemRepository cartItemRepository;
        private final QrOrderBroadcastService staffBroadcastService;
        private final CatalogBroadcastService catalogBroadcastService;
        private final BusinessSettingsRepository businessSettingsRepository;
        private final StoreScopeGuard storeScope;

        // A catalog listing maps hundreds of products, each needing the shop's
        // Tax Mode for its effectiveTaxRate — read it once every couple of
        // seconds instead of once per product. Dropped immediately when the
        // mode is flipped (see onTaxSwitchChanged).
        private static final long TAX_CONTEXT_CACHE_MILLIS = 2_000;
        private volatile long taxContextCheckedAt;
        private volatile TaxCalculator.TaxContext taxContextCache =
                        new TaxCalculator.TaxContext(TaxCalculator.TaxMode.PER_ITEM, 0);

        @PersistenceContext
        private EntityManager entityManager;

        public ProductService(ProductRepository productRepository, CategoryRepository categoryRepository,
                        ProductMapper productMapper,
                        AuditService auditService, UserRepository userRepository,
                        StockItemRepository stockItemRepository,
                        UnitRepository unitRepository,
                        ProductUnitConversionRepository conversionRepository,
                        ProductBundleComponentRepository bundleComponentRepository,
                        PriceListRepository priceListRepository,
                        ProductionRecipeRepository productionRecipeRepository,
                        StockMovementRepository stockMovementRepository,
                        PurchaseRepository purchaseRepository,
                        SaleRepository saleRepository,
                        GoodsReceiptRepository goodsReceiptRepository,
                        SupplierInvoiceRepository supplierInvoiceRepository,
                        StockTransferRepository stockTransferRepository,
                        InventorySnapshotRepository inventorySnapshotRepository,
                        StoreRepository storeRepository,
                        CartItemRepository cartItemRepository,
                        QrOrderBroadcastService staffBroadcastService,
                        CatalogBroadcastService catalogBroadcastService,
                        BusinessSettingsRepository businessSettingsRepository,
                        StoreScopeGuard storeScope) {
                this.storeScope = storeScope;
                this.productRepository = productRepository;
                this.categoryRepository = categoryRepository;
                this.productMapper = productMapper;
                this.auditService = auditService;
                this.userRepository = userRepository;
                this.stockItemRepository = stockItemRepository;
                this.unitRepository = unitRepository;
                this.conversionRepository = conversionRepository;
                this.bundleComponentRepository = bundleComponentRepository;
                this.priceListRepository = priceListRepository;
                this.productionRecipeRepository = productionRecipeRepository;
                this.stockMovementRepository = stockMovementRepository;
                this.purchaseRepository = purchaseRepository;
                this.saleRepository = saleRepository;
                this.goodsReceiptRepository = goodsReceiptRepository;
                this.supplierInvoiceRepository = supplierInvoiceRepository;
                this.stockTransferRepository = stockTransferRepository;
                this.inventorySnapshotRepository = inventorySnapshotRepository;
                this.storeRepository = storeRepository;
                this.cartItemRepository = cartItemRepository;
                this.staffBroadcastService = staffBroadcastService;
                this.catalogBroadcastService = catalogBroadcastService;
                this.businessSettingsRepository = businessSettingsRepository;
        }

        /**
         * Tells every connected staff terminal (POS, Waiter app) and every
         * connected QR-menu customer tab to refetch their cached catalog —
         * called at the end of create/update/delete/archive below, right
         * after each one's audit-log call. Not called from
         * seedSampleProducts (dev/demo bulk utility, not a live staff-edit
         * flow).
         */
        private TaxCalculator.TaxContext taxContext() {
                long now = System.currentTimeMillis();
                if (now - taxContextCheckedAt > TAX_CONTEXT_CACHE_MILLIS) {
                        taxContextCache = TaxCalculator.TaxContext.resolve(businessSettingsRepository);
                        taxContextCheckedAt = now;
                }
                return taxContextCache;
        }

        @org.springframework.context.event.EventListener
        public void onTaxSwitchChanged(SettingsService.TaxSwitchChanged event) {
                taxContextCheckedAt = 0;
        }

        @org.springframework.beans.factory.annotation.Autowired(required = false)
        private org.springframework.cache.CacheManager cacheManager;

        private void broadcastCatalogUpdated() {
                if (cacheManager != null) {
                        var cats = cacheManager.getCache(com.kaknnea.pos.config.CacheConfig.QR_PUBLIC_CATEGORIES);
                        if (cats != null) cats.clear();
                        var menu = cacheManager.getCache(com.kaknnea.pos.config.CacheConfig.QR_PUBLIC_MENU);
                        if (menu != null) menu.clear();
                }
                staffBroadcastService.broadcastCatalogUpdated();
                catalogBroadcastService.broadcastCatalogUpdated();
        }

        @Transactional(readOnly = true)
        public Page<ProductDtos.ProductResponse> search(String q, Long categoryId, Boolean active, Boolean sellable,
                        Boolean stockTracked, Boolean purchasable, Long storeId, String productType, Pageable pageable) {
                String normalizedType = productType == null || productType.isBlank() ? null : productType.trim().toUpperCase(Locale.ROOT);
                // The stock shown is one store's: the store sent (which the caller must be allowed to read), else the caller's own.
                // Without this a search / category filter / barcode lookup showed every store's stock added together.
                final Long stockStoreId = storeScope.catalogStore(storeId);
                Page<Product> page = productRepository.search(
                                q == null ? "" : q.trim(),
                                categoryId,
                                active,
                                sellable,
                                stockTracked,
                                purchasable,
                                normalizedType,
                                pageable);
                Map<Long, BigDecimal> reservedQtyByProductId = reservedSaleQtyMap(stockStoreId, page.getContent());
                Map<Long, StockItem> stockByProductId = stockItemsForStore(stockStoreId);
                return page.map(product -> toProductResponse(
                                product,
                                stockStoreId,
                                reservedQtyByProductId.getOrDefault(product.getId(), BigDecimal.ZERO),
                                stockByProductId));
        }

        /**
         * "SKU-XXXXXX" — 6 random unambiguous alphanumeric characters,
         * retried until unique against the DB (sku is a genuine UNIQUE
         * column — see V1__init.sql — so a collision here would otherwise
         * fail save() with a raw 500, not a clean validation error; see
         * GlobalExceptionHandler, which has no DataIntegrityViolationException
         * handler). Read-only — just returns a free value; the caller still
         * has to actually create/update the product with it.
         */
        @Transactional(readOnly = true)
        public String generateSku() {
                String candidate;
                do {
                        candidate = "SKU-" + randomCode(SKU_RANDOM_LENGTH);
                } while (productRepository.existsBySku(candidate));
                return candidate;
        }

        /**
         * A random, check-digit-valid EAN-13 barcode, retried until unique.
         * `barcode` has no real DB uniqueness constraint today (the JPA
         * entity annotation claims {@code unique = true}, but no Flyway
         * migration ever added that constraint — schema drift), but a
         * generator should never knowingly hand out a duplicate regardless
         * of whether the DB would catch it.
         */
        @Transactional(readOnly = true)
        public String generateBarcode() {
                String candidate;
                do {
                        candidate = randomEan13();
                } while (productRepository.existsByBarcode(candidate));
                return candidate;
        }

        private String randomCode(int length) {
                StringBuilder sb = new StringBuilder(length);
                for (int i = 0; i < length; i++) {
                        sb.append(SKU_ALPHABET.charAt(GENERATOR_RANDOM.nextInt(SKU_ALPHABET.length())));
                }
                return sb.toString();
        }

        /** 12 random digits + the standard EAN-13 check digit (mod 10, alternating 1x/3x weights). */
        private String randomEan13() {
                StringBuilder sb = new StringBuilder(12);
                for (int i = 0; i < 12; i++) {
                        sb.append(GENERATOR_RANDOM.nextInt(10));
                }
                int sum = 0;
                for (int i = 0; i < 12; i++) {
                        int digit = sb.charAt(i) - '0';
                        sum += (i % 2 == 0) ? digit : digit * 3;
                }
                int checkDigit = (10 - (sum % 10)) % 10;
                sb.append(checkDigit);
                return sb.toString();
        }

        @Transactional
        public ProductDtos.ProductResponse create(ProductDtos.ProductRequest request) {
                Product product = new Product();
                apply(product, request, true);
                // The opening stock is written to a stock row: at most 3 decimals as typed, within the row, and the stock
                // unit's whole-number rule. Checked before anything is saved.
                if (request.getInitialStock() != null) {
                        QuantityMath.requireStockMovementQuantity(request.getInitialStock(), "Initial stock",
                                        ProductUnitRules.stockAllowsFraction(product));
                }
                // The opening stock goes to an explicit store: the one sent, else the caller's own (device -> register -> store,
                // or their single permitted store). With none, or several, the answer is a 400 and nothing is saved - never
                // "store 1" or "the first store". A product without opening stock needs no store.
                boolean hasOpeningStock = product.isTrackInventory()
                                && request.getInitialStock() != null
                                && request.getInitialStock().compareTo(BigDecimal.ZERO) > 0;
                Store stockStore = hasOpeningStock ? storeScope.resolveForWrite(request.getStoreId(), "initial stock") : null;
                Product saved = productRepository.save(product);
                if (hasOpeningStock) {
                        ensureStockItem(saved, request.getInitialStock(), stockStore);
                        recordInitialStockMovement(saved, request.getInitialStock(), stockStore);
                }
                var actor = userRepository.findByEmail(SecurityUtil.currentUsername()).orElse(null);
                auditService.log(actor, "PRODUCT_CREATE", "Product", String.valueOf(saved.getId()), null, saved);
                broadcastCatalogUpdated();
                return toProductResponse(saved);
        }

        @Transactional
        public ProductDtos.ProductResponse update(Long id, ProductDtos.ProductRequest request) {
                // The product row lock a goods receipt holds while it folds a new cost in: an edit saved while a receipt is in
                // flight waits for it and loads the committed state. The cost is never written here (see apply).
                Product product = productRepository.findByIdForUpdate(id)
                                .orElseThrow(() -> new ApiException("Product not found"));
                Product before = new Product();
                before.setId(product.getId());
                before.setSku(product.getSku());
                before.setBarcode(product.getBarcode());
                before.setNameEn(product.getNameEn());
                before.setNameKm(product.getNameKm());
                before.setImageUrl(product.getImageUrl());
                before.setDescription(product.getDescription());
                before.setCost(product.getCost());
                before.setPrice(product.getPrice());
                before.setActive(product.isActive());
                before.setSellable(product.isSellable());
                before.setPurchasable(product.isPurchasable());
                before.setTrackInventory(product.isTrackInventory());
                before.setProductType(product.getProductType());
                before.setLowStockThreshold(product.getLowStockThreshold());
                before.setVariantLabel(product.getVariantLabel());
                before.setBundleMode(product.getBundleMode());
                apply(product, request, false);
                Product saved = productRepository.save(product);
                var actor = userRepository.findByEmail(SecurityUtil.currentUsername()).orElse(null);
                auditService.log(actor, "PRODUCT_UPDATE", "Product", String.valueOf(saved.getId()), before, saved);
                broadcastCatalogUpdated();
                return toProductResponse(saved);
        }

        @Transactional
        public ProductDtos.ProductResponse adjustCost(Long id, ProductDtos.CostAdjustRequest request) {
                BigDecimal newCost = request == null ? null : request.getNewCost();
                String reason = request == null || request.getReason() == null ? "" : request.getReason().trim();
                if (reason.isEmpty()) {
                        throw new ApiException("A reason is required to adjust a cost");
                }
                if (reason.length() > 500) {
                        throw new ApiException("The reason can have at most 500 characters");
                }
                if (newCost == null || newCost.signum() < 0) {
                        throw new ApiException("The new cost must be zero or more");
                }
                if (newCost.stripTrailingZeros().scale() > 2 || newCost.precision() - newCost.scale() > 16) {
                        throw new ApiException("The cost can have at most 2 decimal places and 16 integer digits");
                }
                // The same product-row lock a goods receipt takes (PESSIMISTIC_WRITE), then the CURRENT cost under it: an adjustment
                // and a receipt of the same product are serialised, never interleaved.
                Product product = productRepository.findByIdForUpdate(id)
                                .orElseThrow(() -> new ApiException("Product not found"));
                BigDecimal oldCost = productRepository.findCostForUpdate(id).orElse(product.getCost());
                BigDecimal scaled = newCost.setScale(2, java.math.RoundingMode.UNNECESSARY);
                product.setCost(scaled);
                Product saved = productRepository.save(product);
                var actor = userRepository.findByEmail(SecurityUtil.currentUsername()).orElse(null);
                auditService.log(actor, "PRODUCT_COST_ADJUST", "Product", String.valueOf(saved.getId()),
                                java.util.Map.of("cost", oldCost, "sku", saved.getSku()),
                                java.util.Map.of("cost", scaled, "reason", reason, "sku", saved.getSku()));
                broadcastCatalogUpdated();
                return toProductResponse(saved);
        }

        @Transactional
        public void delete(Long id) {
                Product product = productRepository.findById(id)
                                .orElseThrow(() -> new ApiException("Product not found"));
                boolean hasStock = stockItemRepository.findAllByProductId(id).stream()
                                .anyMatch(item -> item.getQuantity() != null && item.getQuantity().compareTo(BigDecimal.ZERO) > 0);
                boolean hasMovements = stockMovementRepository.existsByProductId(id);
                boolean hasGoodsReceipts = goodsReceiptRepository.existsByLinesProductId(id);
                boolean hasSupplierInvoices = supplierInvoiceRepository.existsByLinesProductId(id);
                boolean hasSales = saleRepository.existsByLinesProductId(id);
                boolean hasCartItems = cartItemRepository.existsByProductId(id);
                boolean hasInventorySnapshots = inventorySnapshotRepository.existsByProductId(id);
                if (hasStock || hasMovements || hasGoodsReceipts || hasSupplierInvoices || hasSales
                                || hasCartItems || hasInventorySnapshots) {
                        throw new ApiException("Product has stock or history. Archive it instead of deleting.");
                }
                var actor = userRepository.findByEmail(SecurityUtil.currentUsername()).orElse(null);
                auditService.log(actor, "PRODUCT_DELETE", "Product", String.valueOf(product.getId()), product, null);
                productRepository.delete(product);
                broadcastCatalogUpdated();
        }

        @Transactional
        public ProductDtos.ProductResponse archive(Long id) {
                Product product = productRepository.findById(id)
                                .orElseThrow(() -> new ApiException("Product not found"));
                product.setActive(false);
                product.setSellable(false);
                Product saved = productRepository.save(product);
                var actor = userRepository.findByEmail(SecurityUtil.currentUsername()).orElse(null);
                auditService.log(actor, "PRODUCT_ARCHIVE", "Product", String.valueOf(saved.getId()), null, saved);
                broadcastCatalogUpdated();
                return toProductResponse(saved);
        }

        /** Field-injected and optional so plain unit tests can build the service: a table's store for the waiter catalog. */
        @org.springframework.beans.factory.annotation.Autowired(required = false)
        private com.kaknnea.pos.repository.TableRepository tableRepository;

        /**
         * {@link #posCatalog(Long, Integer, Integer, String, Long)} for a signed-in caller: the stock shown is one store's - the store
         * sent, else the store of {@code tableId}, else the caller's own (bound device -> register -> store, or single membership). A store
         * named either way (sent, or a table's) must be one the caller may read: all-stores access reads any, anyone else only their own (403).
         * With none of those (several stores or none) it is every store together, as before.
         */
        @Transactional(readOnly = true)
        public List<ProductDtos.ProductResponse> posCatalogForCaller(Long sentStoreId, Long tableId, Integer page, Integer size,
                        String q, Long categoryId) {
                // a store that is sent must be one the caller may read (a cashier cannot ask for another branch's stock)
                Long store = sentStoreId == null ? null : storeScope.catalogStore(sentStoreId);
                if (store == null && tableId != null && tableRepository != null) {
                        Long tableStore = tableRepository.findById(tableId)
                                        .map(t -> t.getStore() == null ? null : t.getStore().getId())
                                        .orElse(null);
                        // The table's store is a store the caller names, so it gets the same rule as a sent storeId: a table of another
                        // branch is a 403, not that branch's stock. A table with no store (or none found) falls back to the caller's own store.
                        store = tableStore == null ? null : storeScope.catalogStore(tableStore);
                }
                if (store == null) {
                        store = storeScope.catalogStore(null);
                }
                return posCatalog(store, page, size, q, categoryId);
        }

        @Transactional(readOnly = true)
        public List<ProductDtos.ProductResponse> posCatalog(Long storeId) {
                return posCatalog(storeId, null, null);
        }

        /**
         * The POS catalog, optionally one page at a time (the POS grid loads a
         * small first page and fetches more as the cashier scrolls).
         *
         * With neither {@code page} nor {@code size} this is the WHOLE catalog,
         * exactly as before — other callers (inventory PDF, QR ordering, older
         * app builds) rely on that. With either, the same active + sellable
         * products come back in the same name order, sliced. {@code id} is the
         * tie-break so two products with the same name can't swap places between
         * requests and get skipped or shown twice across pages. A page past the
         * end is simply empty; the response is a plain list, so a short page
         * (fewer than {@code size}) is how the client knows it reached the end.
         */
        @Transactional(readOnly = true)
        public List<ProductDtos.ProductResponse> posCatalog(Long storeId, Integer page, Integer size) {
                return posCatalog(storeId, page, size, null, null);
        }

        /**
         * {@link #posCatalog(Long, Integer, Integer)} narrowed by a search term
         * ({@code q}: English/Khmer name or description, case-insensitive) and/or
         * one {@code categoryId} — for the waiter and QR-menu grids, which page
         * AND search/filter on the server. Blank {@code q} and null
         * {@code categoryId} mean "no narrowing", i.e. exactly the unfiltered
         * behaviour above; filters without page/size return every match.
         */
        @Transactional(readOnly = true)
        public List<ProductDtos.ProductResponse> posCatalog(Long storeId, Integer page, Integer size, String q,
                        Long categoryId) {
                String query = q == null ? "" : q.trim();
                Sort sort = Sort.by(Sort.Order.asc("nameEn"), Sort.Order.asc("id"));
                List<Product> products;
                if (page == null && size == null && query.isEmpty() && categoryId == null) {
                        products = productRepository.findAllByActiveTrueAndSellableTrueOrderByNameEnAsc();
                } else {
                        Pageable pageable;
                        if (page == null && size == null) {
                                pageable = Pageable.unpaged(sort);
                        } else {
                                int safeSize = Math.min(
                                                Math.max(size == null ? POS_CATALOG_DEFAULT_PAGE_SIZE : size, 1),
                                                POS_CATALOG_MAX_PAGE_SIZE);
                                int safePage = Math.max(page == null ? 0 : page, 0);
                                pageable = PageRequest.of(safePage, safeSize, sort);
                        }
                        products = (query.isEmpty() && categoryId == null
                                        ? productRepository.findAllByActiveTrueAndSellableTrue(pageable)
                                        : productRepository.findCatalog(query, categoryId, pageable))
                                        .getContent();
                }
                Map<Long, BigDecimal> reservedQtyByProductId = reservedSaleQtyMap(storeId, products);
                Map<Long, StockItem> stockByProductId = stockItemsForStore(storeId);
                return products.stream()
                                .map(product -> {
                                        ProductDtos.ProductResponse response = toProductResponse(
                                                        product,
                                                        storeId,
                                                        reservedQtyByProductId.getOrDefault(product.getId(), BigDecimal.ZERO),
                                                        stockByProductId);
                                        filterActiveSortedModifiers(product, response);
                                        return response;
                                })
                                .toList();
        }

        @Transactional(readOnly = true)
        public List<ProductDtos.ProductResponse> inventoryCatalog(Long sentStoreId) {
                // The stock shown is one store's: the store sent (which the caller must be allowed to read), else the caller's own.
                final Long storeId = storeScope.catalogStore(sentStoreId);
                List<Product> products = productRepository.findAllByActiveTrueAndTrackInventoryTrueOrderByNameEnAsc();
                Map<Long, BigDecimal> reservedQtyByProductId = reservedSaleQtyMap(storeId, products);
                Map<Long, StockItem> stockByProductId = stockItemsForStore(storeId);
                return products.stream()
                                .map(product -> toProductResponse(
                                                product,
                                                storeId,
                                                reservedQtyByProductId.getOrDefault(product.getId(), BigDecimal.ZERO),
                                                stockByProductId))
                                .toList();
        }

        @Transactional(readOnly = true)
        public List<ProductDtos.ProductResponse> purchasableCatalog(Long sentStoreId) {
                // The stock shown is one store's: the store sent (which the caller must be allowed to read), else the caller's own.
                final Long storeId = storeScope.catalogStore(sentStoreId);
                List<Product> products = productRepository.findAllByActiveTrueAndPurchasableTrueOrderByNameEnAsc();
                Map<Long, BigDecimal> reservedQtyByProductId = reservedSaleQtyMap(storeId, products);
                Map<Long, StockItem> stockByProductId = stockItemsForStore(storeId);
                return products.stream()
                                .map(product -> toProductResponse(
                                                product,
                                                storeId,
                                                reservedQtyByProductId.getOrDefault(product.getId(), BigDecimal.ZERO),
                                                stockByProductId))
                                .toList();
        }

        @Transactional(readOnly = true)
        public ProductConversionDtos.ProductHistoryResponse history(Long productId) {
                productRepository.findById(productId).orElseThrow(() -> new ApiException("Product not found"));
                List<ProductConversionDtos.HistoryEntry> entries = new ArrayList<>();

                stockMovementRepository.findAllByProductIdOrderByCreatedAtDesc(productId).forEach(movement -> {
                        ProductConversionDtos.HistoryEntry entry = new ProductConversionDtos.HistoryEntry();
                        entry.setSource("STOCK");
                        entry.setEventType(movement.getMovementType());
                        entry.setQuantity(movement.getQuantity());
                        entry.setNotes(movement.getReason());
                        entry.setCreatedAt(movement.getCreatedAt().toString());
                        entries.add(entry);
                });

                addHistoryRows(entries, "PURCHASE", purchaseRepository.findProductHistoryRows(productId));
                addHistoryRows(entries, "GRN", goodsReceiptRepository.findProductHistoryRows(productId));
                addHistoryRows(entries, "SUPPLIER_INVOICE", supplierInvoiceRepository.findProductHistoryRows(productId));
                addHistoryRows(entries, "TRANSFER", stockTransferRepository.findProductHistoryRows(productId));
                addHistoryRows(entries, "COUNT", inventorySnapshotRepository.findProductHistoryRows(productId));

                entries.sort((left, right) -> right.getCreatedAt().compareTo(left.getCreatedAt()));
                ProductConversionDtos.ProductHistoryResponse response = new ProductConversionDtos.ProductHistoryResponse();
                response.setEntries(entries);
                return response;
        }

        private void addHistoryRows(
                        List<ProductConversionDtos.HistoryEntry> entries,
                        String source,
                        List<Object[]> rows) {
                rows.forEach(row -> {
                        ProductConversionDtos.HistoryEntry entry = new ProductConversionDtos.HistoryEntry();
                        entry.setSource(source);
                        entry.setEventType((String) row[0]);
                        entry.setQuantity((BigDecimal) row[1]);
                        entry.setNotes(row[2] == null ? null : row[2].toString());
                        entry.setCreatedAt(row[3] == null ? null : row[3].toString());
                        entries.add(entry);
                });
        }

        @Transactional
        public ProductDtos.SampleSeedResponse seedSampleProducts(ProductDtos.SampleSeedRequest request) {
                String businessType = request != null && request.getBusinessType() != null
                                ? request.getBusinessType().trim().toUpperCase(Locale.ROOT)
                                : "";
                if (businessType.isBlank()) {
                        throw new ApiException("Business type is required");
                }

                if (request != null && Boolean.TRUE.equals(request.getResetAll())) {
                        resetAllCommerceData();
                }

                SeedPlan plan = buildSeedPlan(businessType);
                if (plan == null) {
                        throw new ApiException("Unsupported business type");
                }

                AtomicInteger categoriesCreated = new AtomicInteger(0);
                AtomicInteger productsCreated = new AtomicInteger(0);
                Map<String, Category> categoryMap = new HashMap<>();
                Map<String, Product> seededProducts = new HashMap<>();

                for (String categoryNameEn : plan.categories) {
                        Category category = categoryRepository.findFirstByNameEnIgnoreCase(categoryNameEn)
                                        .orElseGet(() -> {
                                                Category created = new Category();
                                                created.setNameEn(categoryNameEn);
                                                created.setNameKm(plan.categoryKmNames.getOrDefault(categoryNameEn,
                                                                categoryNameEn));
                                                created.setActive(true);
                                                categoriesCreated.incrementAndGet();
                                                return categoryRepository.save(created);
                                        });
                        categoryMap.put(categoryNameEn, category);
                }

                Store seedStore = null;
                for (SeedProduct item : plan.products) {
                        Category category = categoryMap.get(item.categoryNameEn);
                        if (category == null) {
                                continue;
                        }
                        Product existing = productRepository.findFirstBySku(item.sku).orElse(null);
                        Product product = existing != null ? existing : new Product();
                        product.setSku(item.sku);
                        product.setBarcode(item.barcode);
                        product.setNameEn(item.nameEn);
                        product.setNameKm(item.nameKm);
                        if (existing == null) {
                                product.setCost(item.cost); // an existing product keeps the cost receipts gave it
                        }
                        product.setPrice(item.price);
                        product.setActive(true);
                        product.setSellable(item.sellable);
                        product.setPurchasable(item.purchasable);
                        product.setTrackInventory(item.trackInventory);
                        product.setProductType(item.productType);
                        product.setLowStockThreshold(item.lowStockThreshold);
                        product.setCategory(category);
                        product.setSaleUnit(resolveUnitByCode(item.saleUnitCode));
                        product.setPurchaseUnit(resolveUnitByCode(item.purchaseUnitCode));
                        product.setStockUnit(resolveUnitByCode(item.stockUnitCode));
                        Product saved = productRepository.save(product);
                        seededProducts.put(item.sku, saved);
                        if (existing == null) {
                                productsCreated.incrementAndGet();
                        }
                        if (item.initialStock != null && item.trackInventory) {
                                if (seedStore == null) {
                                        // sample stock goes to the caller's own store; 400 when none can be resolved
                                        seedStore = storeScope.resolveForWrite(null, "sample products");
                                }
                                ensureStockItem(saved, item.initialStock, seedStore);
                        }
                }

                seedProductionScenarioIfNeeded(businessType, seededProducts);

                ProductDtos.SampleSeedResponse response = new ProductDtos.SampleSeedResponse();
                response.setBusinessType(businessType);
                response.setCategoriesCreated(categoriesCreated.get());
                response.setProductsCreated(productsCreated.get());
                return response;
        }

        private void resetAllCommerceData() {
                // Safety net: if the FK checks are disabled for the reset below,
                // ALWAYS re-enable them afterwards — even if a DELETE throws and
                // the surrounding @Transactional rolls back. FOREIGN_KEY_CHECKS is
                // session-scoped, so leaving it 0 on a pooled connection would leak
                // into unrelated subsequent requests (data corruption risk).
                // The deletes below are already ordered child-before-parent, so the
                // FK-checks toggle is only a defensive backstop.
                try {
                        entityManager.createNativeQuery("SET FOREIGN_KEY_CHECKS=0").executeUpdate();
                        deleteResetTables();
                } finally {
                        entityManager.createNativeQuery("SET FOREIGN_KEY_CHECKS=1").executeUpdate();
                }
        }

        private void deleteResetTables() {
                entityManager.createNativeQuery("DELETE FROM payment_audit_log").executeUpdate();
                entityManager.createNativeQuery("DELETE FROM transactions").executeUpdate();
                entityManager.createNativeQuery("DELETE FROM payments").executeUpdate();
                entityManager.createNativeQuery("DELETE FROM sale_discounts").executeUpdate();
                entityManager.createNativeQuery("DELETE FROM sale_lines").executeUpdate();
                entityManager.createNativeQuery("DELETE FROM sale_items").executeUpdate();
                entityManager.createNativeQuery("DELETE FROM sales").executeUpdate();
                entityManager.createNativeQuery("DELETE FROM cart_items").executeUpdate();
                entityManager.createNativeQuery("DELETE FROM carts").executeUpdate();
                entityManager.createNativeQuery("DELETE FROM production_order_lines").executeUpdate();
                entityManager.createNativeQuery("DELETE FROM production_orders").executeUpdate();
                entityManager.createNativeQuery("DELETE FROM production_recipe_lines").executeUpdate();
                entityManager.createNativeQuery("DELETE FROM production_recipes").executeUpdate();
                entityManager.createNativeQuery("DELETE FROM stock_movements").executeUpdate();
                entityManager.createNativeQuery("DELETE FROM stock_items").executeUpdate();
                entityManager.createNativeQuery("DELETE FROM stocks").executeUpdate();
                entityManager.createNativeQuery("DELETE FROM product_images").executeUpdate();
                entityManager.createNativeQuery("DELETE FROM product_modifier_groups").executeUpdate();
                entityManager.createNativeQuery("DELETE FROM products").executeUpdate();
                entityManager.createNativeQuery("DELETE FROM categories").executeUpdate();
                entityManager.createNativeQuery("DELETE FROM customer_credit_accounts").executeUpdate();
                entityManager.createNativeQuery("UPDATE customers SET credit_balance = 0").executeUpdate();
        }

        private SeedPlan buildSeedPlan(String businessType) {
                switch (businessType) {
                        case "COFFEE_SHOP":
                                return SeedPlan.coffeeShop();
                        case "RESTAURANT":
                                return SeedPlan.restaurant();
                        case "MART":
                                return SeedPlan.mart();
                        case "BAKERY":
                                return SeedPlan.bakery();
                        case "SALON":
                                return SeedPlan.salon();
                        case "MEATBALL_RETAIL":
                                return SeedPlan.meatballRetail();
                        case "WHOLESALE":
                                return SeedPlan.wholesale();
                        case "PRODUCTION":
                                return SeedPlan.production();
                        default:
                                return null;
                }
        }

        /**
         * Copies the request onto the product. The cost is written ONLY for a new product ({@code writeCost}): on an existing
         * product it belongs to goods receipts (weighted average) and to {@link #adjustCost}, so a stale cost in an edit form is
         * ignored instead of overwriting a receipt's.
         */
        private void apply(Product product, ProductDtos.ProductRequest request, boolean writeCost) {
                product.setSku(request.getSku().trim());
                String normalizedBarcode = request.getBarcode() == null ? null : request.getBarcode().trim();
                if (normalizedBarcode == null || normalizedBarcode.isBlank()) {
                        normalizedBarcode = product.getBarcode() != null && !product.getBarcode().isBlank()
                                        ? product.getBarcode()
                                        : generateBarcode();
                }
                product.setBarcode(normalizedBarcode);
                product.setNameEn(request.getNameEn().trim());
                product.setNameKm(request.getNameKm().trim());
                product.setImageUrl(request.getImageUrl());
                product.setDescription(request.getDescription() == null || request.getDescription().isBlank()
                                ? null
                                : request.getDescription().trim());
                if (writeCost) {
                        product.setCost(request.getCost());
                }
                product.setPrice(request.getPrice());
                if (request.getTaxRate() < 0 || request.getTaxRate() > 1) {
                        throw new ApiException("Tax rate must be between 0% and 100%");
                }
                product.setTaxRate(request.getTaxRate());
                product.setTaxEnabled(request.getTaxEnabled() != null ? request.getTaxEnabled() : request.getTaxRate() > 0);
                product.setActive(request.isActive());
                product.setSellable(request.isSellable());
                product.setPurchasable(request.isPurchasable());
                product.setTrackInventory(request.isTrackInventory());
                product.setProductType(request.getProductType().trim().toUpperCase(Locale.ROOT));
                product.setVariantLabel(request.getVariantLabel() == null || request.getVariantLabel().isBlank() ? null : request.getVariantLabel().trim());
                product.setBundleMode(request.getBundleMode() == null || request.getBundleMode().isBlank() ? null : request.getBundleMode().trim().toUpperCase(Locale.ROOT));
                product.setLowStockThreshold(request.getLowStockThreshold());
                if (request.getCategoryId() == null) {
                        throw new ApiException("Category is required");
                }
                Category category = categoryRepository.findById(request.getCategoryId())
                                .orElseThrow(() -> new ApiException("Category not found"));
                product.setCategory(category);
                Unit defaultUnit = defaultUnit();
                product.setSaleUnit(resolveUnit(request.getSaleUnitId(), defaultUnit.getId()));
                product.setPurchaseUnit(resolveUnit(request.getPurchaseUnitId(), defaultUnit.getId()));
                product.setStockUnit(resolveUnit(request.getStockUnitId(), defaultUnit.getId()));
                if (request.getParentProductId() != null) {
                        Product parent = productRepository.findById(request.getParentProductId())
                                        .orElseThrow(() -> new ApiException("Parent product not found"));
                        if (product.getId() != null && product.getId().equals(parent.getId())) {
                                throw new ApiException("Product cannot be its own parent");
                        }
                        product.setParentProduct(parent);
                } else {
                        product.setParentProduct(null);
                }
                validateProduct(product);
                applyImages(product, request);
                applyBundleComponents(product, request);
        }

        private Unit resolveUnit(Long unitId, Long defaultId) {
                Long resolvedId = unitId != null ? unitId : defaultId;
                return unitRepository.findById(resolvedId)
                                .orElseThrow(() -> new ApiException("Unit not found"));
        }

        private Unit defaultUnit() {
                return unitRepository.findByCode("EACH")
                                .orElseThrow(() -> new ApiException("Default unit missing"));
        }

        private Unit resolveUnitByCode(String unitCode) {
                if (unitCode == null || unitCode.isBlank()) {
                        return defaultUnit();
                }
                return unitRepository.findByCode(unitCode.trim().toUpperCase(Locale.ROOT))
                                .orElseGet(this::defaultUnit);
        }

        /**
         * Puts the stock a new item starts with into the movement log, so
         * Inventory History adds up to the quantity on hand — without this the
         * first quantity existed only on the stock row and no history entry
         * ever explained it.
         */
        private void recordInitialStockMovement(Product product, BigDecimal quantity, Store store) {
                StockMovement movement = new StockMovement();
                movement.setStore(store);
                movement.setProduct(product);
                movement.setQuantity(quantity);
                movement.setMovementType("STOCK_IN");
                movement.setReason("Initial stock");
                movement.setCreatedBy(SecurityUtil.currentUsername());
                stockMovementRepository.save(movement);
        }

        private void ensureStockItem(Product product, BigDecimal quantity, Store store) {
                StockItem stockItem = stockItemRepository.findByProductIdAndStoreId(product.getId(), store.getId())
                                .orElseGet(() -> {
                                        StockItem item = new StockItem();
                                        item.setProduct(product);
                                        item.setStore(store);
                                        item.setQuantity(BigDecimal.ZERO);
                                        item.setLowStockThreshold(product.getLowStockThreshold());
                                        return item;
                                });
                stockItem.setQuantity(quantity);
                stockItem.setLowStockThreshold(product.getLowStockThreshold());
                stockItemRepository.save(stockItem);
        }

        private void seedProductionScenarioIfNeeded(String businessType, Map<String, Product> seededProducts) {
                if (!"PRODUCTION".equals(businessType)) {
                        return;
                }
                Product outputProduct = seededProducts.get("MB-FIN-001");
                if (outputProduct == null) {
                        return;
                }
                boolean exists = productionRecipeRepository.existsByOutputProductIdAndNameIgnoreCase(
                                outputProduct.getId(),
                                "Beef Meatball Base Batch");
                if (exists) {
                        return;
                }

                ProductionRecipe recipe = new ProductionRecipe();
                recipe.setName("Beef Meatball Base Batch");
                recipe.setOutputProduct(outputProduct);
                recipe.setOutputQuantity(new BigDecimal("20.00"));
                recipe.setActive(true);
                recipe.setNotes("Sample recipe for beef meatball production: 20 retail packs per batch.");
                recipe.setLines(new ArrayList<>());

                addRecipeLine(recipe, seededProducts.get("MB-RAW-001"), new BigDecimal("8.00"));
                addRecipeLine(recipe, seededProducts.get("MB-RAW-002"), new BigDecimal("1.00"));
                addRecipeLine(recipe, seededProducts.get("MB-RAW-003"), new BigDecimal("0.40"));
                addRecipeLine(recipe, seededProducts.get("MB-RAW-004"), new BigDecimal("0.20"));
                addRecipeLine(recipe, seededProducts.get("MB-RAW-005"), new BigDecimal("0.15"));
                addRecipeLine(recipe, seededProducts.get("MB-RAW-006"), new BigDecimal("0.05"));
                addRecipeLine(recipe, seededProducts.get("MB-RAW-007"), new BigDecimal("1.20"));
                addRecipeLine(recipe, seededProducts.get("MB-PKG-001"), new BigDecimal("20.00"));

                productionRecipeRepository.save(recipe);
        }

        private void addRecipeLine(ProductionRecipe recipe, Product componentProduct, BigDecimal quantity) {
                if (componentProduct == null) {
                        return;
                }
                ProductionRecipeLine line = new ProductionRecipeLine();
                line.setRecipe(recipe);
                line.setComponentProduct(componentProduct);
                line.setComponentQuantity(quantity);
                recipe.getLines().add(line);
        }

        private void validateProduct(Product product) {
                if (product.isSellable() && product.getPrice() == null) {
                        throw new ApiException("Sellable products require a price");
                }
                if (product.isTrackInventory() && product.getLowStockThreshold() == null) {
                        throw new ApiException("Tracked products require a low stock threshold");
                }
                if (product.isPurchasable() && product.getPurchaseUnit() == null) {
                        throw new ApiException("Purchasable products require a purchase unit");
                }
                if (!List.of("SALE_ITEM", "STOCK_ITEM", "SERVICE", "INGREDIENT", "CONVERSION_ONLY")
                                .contains(product.getProductType())) {
                        if (!List.of("VARIANT_PARENT", "VARIANT", "BUNDLE").contains(product.getProductType())) {
                                throw new ApiException("Unsupported product type");
                        }
                }
                if ("VARIANT".equals(product.getProductType()) && product.getParentProduct() == null) {
                        throw new ApiException("Variants require a parent product");
                }
                if ("BUNDLE".equals(product.getProductType()) && product.getBundleMode() == null) {
                        throw new ApiException("Bundles require a bundle mode");
                }
        }

        private void applyBundleComponents(Product product, ProductDtos.ProductRequest request) {
                product.getBundleComponents().clear();
                if (!"BUNDLE".equals(product.getProductType())) {
                        return;
                }
                if (request.getBundleComponents() == null || request.getBundleComponents().isEmpty()) {
                        throw new ApiException("Bundles require at least one component");
                }
                for (ProductDtos.ProductBundleComponentRequest componentRequest : request.getBundleComponents()) {
                        Product componentProduct = productRepository.findById(componentRequest.getComponentProductId())
                                        .orElseThrow(() -> new ApiException("Bundle component product not found"));
                        if (product.getId() != null && product.getId().equals(componentProduct.getId())) {
                                throw new ApiException("Bundle cannot include itself");
                        }
                        ProductBundleComponent component = new ProductBundleComponent();
                        component.setBundleProduct(product);
                        component.setComponentProduct(componentProduct);
                        component.setComponentQuantity(componentRequest.getComponentQuantity());
                        product.getBundleComponents().add(component);
                }
        }

        private Map<Long, StockItem> stockItemsForStore(Long storeId) {
                if (storeId == null) {
                        return null;
                }
                Map<Long, StockItem> map = new java.util.HashMap<>();
                for (StockItem item : stockItemRepository.findAllByStoreId(storeId)) {
                        if (item.getProduct() != null && item.getProduct().getId() != null) {
                                map.put(item.getProduct().getId(), item);
                        }
                }
                return map;
        }

        private ProductDtos.ProductResponse toProductResponse(Product product) {
                return toProductResponse(product, null, BigDecimal.ZERO, null);
        }

        private ProductDtos.ProductResponse toProductResponse(Product product, Long storeId) {
                return toProductResponse(product, storeId, BigDecimal.ZERO, null);
        }

        private ProductDtos.ProductResponse toProductResponse(Product product, Long storeId, BigDecimal reservedSaleQty) {
                return toProductResponse(product, storeId, reservedSaleQty, null);
        }

        private ProductDtos.ProductResponse toProductResponse(Product product, Long storeId, BigDecimal reservedSaleQty,
                        Map<Long, StockItem> preloadedStoreStock) {
                ProductDtos.ProductResponse response = productMapper.toResponse(product);
                // Product cost is only for those who hold COST_VIEW (owner, manager, accountant). A request with no security context
                // (internal callers, unit tests) is not a user and is left alone.
                org.springframework.security.core.Authentication caller =
                                org.springframework.security.core.context.SecurityContextHolder.getContext().getAuthentication();
                if (caller != null && caller.isAuthenticated() && !com.kaknnea.pos.util.RoleUtil.hasAuthority("PERM_COST_VIEW")) {
                        response.setCost(null);
                }
                response.setEffectiveTaxRate(TaxCalculator.effectiveRate(
                                taxContext(), product.isTaxEnabled(), product.getTaxRate()));
                Unit defaultUnit = defaultUnit();
                if (response.getSaleUnitId() == null) {
                        response.setSaleUnitId(defaultUnit.getId());
                        response.setSaleUnitCode(defaultUnit.getCode());
                }
                response.setSaleUnitBaseGroup(unitBaseGroup(product.getSaleUnit(), defaultUnit));
                response.setSaleUnitAllowsFraction(product.getSaleUnit() == null || product.getSaleUnit().isAllowsFraction());
                response.setSaleUnitConversionFactor(unitConversionFactor(product.getSaleUnit(), defaultUnit));
                if (response.getPurchaseUnitId() == null) {
                        response.setPurchaseUnitId(defaultUnit.getId());
                        response.setPurchaseUnitCode(defaultUnit.getCode());
                }
                if (response.getStockUnitId() == null) {
                        response.setStockUnitId(defaultUnit.getId());
                        response.setStockUnitCode(defaultUnit.getCode());
                }
                response.setStockUnitBaseGroup(unitBaseGroup(product.getStockUnit(), defaultUnit));
                response.setStockUnitAllowsFraction(product.getStockUnit() == null || product.getStockUnit().isAllowsFraction());
                response.setStockUnitConversionFactor(unitConversionFactor(product.getStockUnit(), defaultUnit));
                BigDecimal quantity = BigDecimal.ZERO;
                BigDecimal threshold = product.getLowStockThreshold();
                if (storeId != null) {
                        StockItem stockItem = preloadedStoreStock != null
                                        ? preloadedStoreStock.get(product.getId())
                                        : stockItemRepository.findByProductIdAndStoreId(product.getId(), storeId).orElse(null);
                        quantity = stockItem != null ? stockItem.getQuantity() : BigDecimal.ZERO;
                        if (stockItem != null && stockItem.getLowStockThreshold() != null) {
                                threshold = stockItem.getLowStockThreshold();
                        }
                } else {
                        List<StockItem> stockItems = stockItemRepository.findAllByProductId(product.getId());
                        for (StockItem stockItem : stockItems) {
                                quantity = quantity.add(stockItem.getQuantity() == null ? BigDecimal.ZERO : stockItem.getQuantity());
                        }
                }
                response.setStock(quantity);
                BigDecimal availableSaleQty = convertStockToSaleQuantity(product, quantity)
                                .subtract(reservedSaleQty == null ? BigDecimal.ZERO : reservedSaleQty)
                                .max(BigDecimal.ZERO);
                response.setAvailableSaleQty(availableSaleQty);
                response.setLowStockThreshold(threshold);
                BigDecimal saleThreshold = convertStockToSaleQuantity(product, threshold == null ? BigDecimal.ZERO : threshold);
                response.setOutOfStock(product.isTrackInventory() && availableSaleQty.compareTo(BigDecimal.ZERO) <= 0);
                response.setLowStock(product.isTrackInventory() && availableSaleQty.compareTo(BigDecimal.ZERO) > 0
                                && availableSaleQty.compareTo(saleThreshold) <= 0);
                response.setParentProductId(product.getParentProduct() != null ? product.getParentProduct().getId() : null);
                response.setParentProductNameEn(product.getParentProduct() != null ? product.getParentProduct().getNameEn() : null);
                response.setVariantLabel(product.getVariantLabel());
                response.setBundleMode(product.getBundleMode());
                response.setResolvedPrice(resolvePrice(product));
                response.setBundleComponents(product.getBundleComponents().stream().map(component -> {
                        ProductDtos.ProductBundleComponentResponse componentResponse = new ProductDtos.ProductBundleComponentResponse();
                        componentResponse.setId(component.getId());
                        componentResponse.setComponentProductId(component.getComponentProduct().getId());
                        componentResponse.setComponentProductNameEn(component.getComponentProduct().getNameEn());
                        componentResponse.setComponentProductNameKm(component.getComponentProduct().getNameKm());
                        componentResponse.setComponentQuantity(component.getComponentQuantity());
                        return componentResponse;
                }).toList());
                return response;
        }

        private void filterActiveSortedModifiers(Product product, ProductDtos.ProductResponse response) {
                if (product.getModifierGroups() == null) {
                        response.setModifierGroups(List.of());
                        return;
                }
                response.setModifierGroups(product.getModifierGroups().stream()
                                .filter(ModifierGroup::isActive)
                                .sorted(java.util.Comparator.comparingInt(ModifierGroup::getDisplayOrder))
                                .map(group -> {
                                        ProductDtos.ModifierGroupSummary groupDto = productMapper.toModifierGroupSummary(group);
                                        List<ProductDtos.ModifierOptionSummary> activeOptions = group.getOptions() == null
                                                        ? List.of()
                                                        : group.getOptions().stream()
                                                                        .filter(ModifierOption::isActive)
                                                                        .sorted(java.util.Comparator.comparingInt(ModifierOption::getDisplayOrder))
                                                                        .map(productMapper::toModifierOptionSummary)
                                                                        .toList();
                                        groupDto.setOptions(activeOptions);
                                        return groupDto;
                                })
                                .toList());
        }

        private String unitBaseGroup(Unit configuredUnit, Unit fallbackUnit) {
                Unit unit = configuredUnit != null ? configuredUnit : fallbackUnit;
                return unit != null ? unit.getBaseUnitGroup() : null;
        }

        private BigDecimal unitConversionFactor(Unit configuredUnit, Unit fallbackUnit) {
                Unit unit = configuredUnit != null ? configuredUnit : fallbackUnit;
                if (unit == null || unit.getConversionFactor() == null || unit.getConversionFactor().compareTo(BigDecimal.ZERO) <= 0) {
                        return BigDecimal.ONE;
                }
                return unit.getConversionFactor();
        }

        private BigDecimal convertStockToSaleQuantity(Product product, BigDecimal stockQuantity) {
                BigDecimal safeStockQuantity = stockQuantity == null ? BigDecimal.ZERO : stockQuantity;
                Unit saleUnit = product.getSaleUnit();
                Unit stockUnit = product.getStockUnit();
                if (saleUnit == null || stockUnit == null) {
                        return safeStockQuantity;
                }
                if (saleUnit.getId() != null && saleUnit.getId().equals(stockUnit.getId())) {
                        return safeStockQuantity;
                }
                if (saleUnit.getBaseUnitGroup() == null || stockUnit.getBaseUnitGroup() == null
                                || !saleUnit.getBaseUnitGroup().equalsIgnoreCase(stockUnit.getBaseUnitGroup())) {
                        return safeStockQuantity;
                }
                BigDecimal saleFactor = unitConversionFactor(saleUnit, saleUnit);
                BigDecimal stockFactor = unitConversionFactor(stockUnit, stockUnit);
                if (saleFactor.compareTo(BigDecimal.ZERO) <= 0 || stockFactor.compareTo(BigDecimal.ZERO) <= 0) {
                        return safeStockQuantity;
                }
                return safeStockQuantity.multiply(stockFactor)
                                .divide(saleFactor, 3, java.math.RoundingMode.HALF_UP)
                                .stripTrailingZeros();
        }

        private Map<Long, BigDecimal> reservedSaleQtyMap(Long storeId, List<Product> products) {
                if (products == null || products.isEmpty()) {
                        return Map.of();
                }
                List<Long> productIds = products.stream()
                                .map(Product::getId)
                                .filter(Objects::nonNull)
                                .toList();
                if (productIds.isEmpty()) {
                        return Map.of();
                }
                Map<Long, BigDecimal> reservedQtyByProductId = new HashMap<>();
                saleRepository.findReservedQuantitiesByProductIds(productIds, storeId, null).forEach(view ->
                                reservedQtyByProductId.put(
                                                view.getProductId(),
                                                view.getReservedQty() == null ? BigDecimal.ZERO : view.getReservedQty()));
                return reservedQtyByProductId;
        }

        @Transactional(readOnly = true)
        public ProductDtos.ProductResponse getById(Long id) {
                Product product = productRepository.findById(id)
                                .orElseThrow(() -> new ApiException("Product not found"));
                return toProductResponse(product);
        }

        private BigDecimal resolvePrice(Product product) {
                for (PriceList priceList : priceListRepository.findEffectiveLists(java.time.Instant.now())) {
                        for (PriceListItem item : priceList.getItems()) {
                                if (Objects.equals(item.getProduct().getId(), product.getId())) {
                                        return item.getPrice();
                                }
                        }
                }
                return product.getPrice();
        }

        private static final class SeedPlan {
                private final List<String> categories;
                private final Map<String, String> categoryKmNames;
                private final List<SeedProduct> products;

                private SeedPlan(List<String> categories, Map<String, String> categoryKmNames,
                                List<SeedProduct> products) {
                        this.categories = categories;
                        this.categoryKmNames = categoryKmNames;
                        this.products = products;
                }

                /**
                 * A real Phnom Penh Khmer coffee-shop menu (ហាងកាហ្វេ) — the iced
                 * condensed-milk coffee, sugarcane juice, kuy teav and num pang here
                 * are what an actual PP shop sells, not a generic international
                 * cafe menu.
                 */
                private static SeedPlan coffeeShop() {
                        Map<String, String> categoryKm = new HashMap<>();
                        categoryKm.put("Coffee", "កាហ្វេ");
                        categoryKm.put("Tea & Coolers", "តែ និងភេសជ្ជៈត្រជាក់");
                        categoryKm.put("Khmer Breakfast", "អាហារពេលព្រឹកខ្មែរ");
                        categoryKm.put("Pastries", "នំប៉័ង និងកុម្មង់");
                        categoryKm.put("Combos", "ឈុតកុម្ម៉ូ");
                        List<String> categories = List.of("Coffee", "Tea & Coolers", "Khmer Breakfast", "Pastries", "Combos");
                        List<SeedProduct> products = new ArrayList<>();
                        products.add(new SeedProduct("CF-001", "880100001", "Iced Black Coffee", "កាហ្វេទឹកកកខ្មៅ", "Coffee",
                                        new BigDecimal("1800"), new BigDecimal("5000")));
                        products.add(new SeedProduct("CF-002", "880100002", "Iced Coffee with Condensed Milk", "កាហ្វេទឹកដោះគោកក", "Coffee",
                                        new BigDecimal("2200"), new BigDecimal("6000")));
                        products.add(new SeedProduct("CF-003", "880100003", "Cafe Latte", "កាហ្វេឡាតេ", "Coffee",
                                        new BigDecimal("3400"), new BigDecimal("7500")));
                        products.add(new SeedProduct("TC-001", "880100004", "Iced Lemon Tea", "តែក្រូចឆ្មារត្រជាក់", "Tea & Coolers",
                                        new BigDecimal("1800"), new BigDecimal("4500")));
                        products.add(new SeedProduct("TC-002", "880100005", "Sugarcane Juice", "ទឹកអំពៅ", "Tea & Coolers",
                                        new BigDecimal("1200"), new BigDecimal("3500")));
                        products.add(new SeedProduct("TC-003", "880100006", "Thai Milk Tea", "តែទឹកដោះគោ", "Tea & Coolers",
                                        new BigDecimal("2400"), new BigDecimal("6000")));
                        products.add(new SeedProduct("KB-001", "880100007", "Kuy Teav Phnom Penh", "គុយទាវភ្នំពេញ", "Khmer Breakfast",
                                        new BigDecimal("3500"), new BigDecimal("8000")));
                        products.add(new SeedProduct("KB-002", "880100008", "Grilled Pork with Rice", "បាយសាច់ជូរ", "Khmer Breakfast",
                                        new BigDecimal("4000"), new BigDecimal("9000")));
                        products.add(new SeedProduct("PS-001", "880100009", "Butter Croissant", "ក្រូសង់ប៊ឺ", "Pastries",
                                        new BigDecimal("2200"), new BigDecimal("4800")));
                        products.add(new SeedProduct("PS-002", "880100010", "Cambodian Sandwich", "នំបុ័ងសាច់", "Pastries",
                                        new BigDecimal("2600"), new BigDecimal("6000")));
                        products.add(new SeedProduct("CB-001", "880100011", "Latte and Croissant Set", "ឡាតេ និងក្រូសង់", "Combos",
                                        new BigDecimal("5200"), new BigDecimal("11000")));
                        products.add(new SeedProduct("CB-002", "880100012", "Kuy Teav and Iced Coffee Set", "គុយទាវ និងកាហ្វេទឹកកក", "Combos",
                                        new BigDecimal("5000"), new BigDecimal("12500")));
                        return new SeedPlan(categories, categoryKm, products);
                }

                /**
                 * A real Phnom Penh Khmer restaurant menu — national/iconic dishes
                 * (Fish Amok, Beef Lok Lak, Prahok Ktis, Kuy Teav, Nom Banh Chok) with
                 * the sour fish soup Cambodians actually call Somlor Machu, not the
                 * Thai Tom Yum the old placeholder menu had.
                 */
                private static SeedPlan restaurant() {
                        Map<String, String> categoryKm = new HashMap<>();
                        categoryKm.put("Starters", "ម្ហូបចាប់ផ្តើម");
                        categoryKm.put("Main Dishes", "ម្ហូបចម្បង");
                        categoryKm.put("Noodle & Rice", "មី និងបាយ");
                        categoryKm.put("Drinks", "ភេសជ្ជៈ");
                        categoryKm.put("Desserts", "បង្អែម");
                        List<String> categories = List.of("Starters", "Main Dishes", "Noodle & Rice", "Drinks", "Desserts");
                        List<SeedProduct> products = new ArrayList<>();
                        products.add(new SeedProduct("RS-ST-001", "880200001", "Fresh Spring Rolls", "ណែមស្រស់", "Starters",
                                        new BigDecimal("3500"), new BigDecimal("7000")));
                        products.add(new SeedProduct("RS-ST-002", "880200002", "Fermented Fish Dip with Vegetables", "ប្រហុកខ្ទិះ", "Starters",
                                        new BigDecimal("4000"), new BigDecimal("8500")));
                        products.add(new SeedProduct("RS-MD-001", "880200003", "Beef Lok Lak", "ឡុកឡាក់គោ", "Main Dishes",
                                        new BigDecimal("9000"), new BigDecimal("18000")));
                        products.add(new SeedProduct("RS-MD-002", "880200004", "Fish Amok", "អាម៉ុកត្រី", "Main Dishes",
                                        new BigDecimal("9500"), new BigDecimal("19000")));
                        products.add(new SeedProduct("RS-MD-003", "880200005", "Khmer Red Curry", "ការីខ្មែរ", "Main Dishes",
                                        new BigDecimal("8800"), new BigDecimal("17500")));
                        products.add(new SeedProduct("RS-MD-004", "880200006", "Sour Fish Soup", "សម្លម្ជូរត្រី", "Main Dishes",
                                        new BigDecimal("7800"), new BigDecimal("15500")));
                        products.add(new SeedProduct("RS-NR-001", "880200007", "Kuy Teav Phnom Penh", "គុយទាវភ្នំពេញ", "Noodle & Rice",
                                        new BigDecimal("3800"), new BigDecimal("8000")));
                        products.add(new SeedProduct("RS-NR-002", "880200008", "Khmer Noodles", "នំបញ្ចុក", "Noodle & Rice",
                                        new BigDecimal("3500"), new BigDecimal("7000")));
                        products.add(new SeedProduct("RS-DR-001", "880200009", "Fresh Orange Juice", "ទឹកក្រូចស្រស់", "Drinks",
                                        new BigDecimal("2800"), new BigDecimal("6000")));
                        products.add(new SeedProduct("RS-DR-002", "880200010", "Sugarcane Juice", "ទឹកអំពៅ", "Drinks",
                                        new BigDecimal("1200"), new BigDecimal("3500")));
                        products.add(new SeedProduct("RS-DS-001", "880200011", "Mango Sticky Rice", "បាយដំណើបស្វាយ", "Desserts",
                                        new BigDecimal("4200"), new BigDecimal("8000")));
                        products.add(new SeedProduct("RS-DS-002", "880200012", "Coconut Jelly", "ចាហួយដូង", "Desserts",
                                        new BigDecimal("1800"), new BigDecimal("4200")));
                        return new SeedPlan(categories, categoryKm, products);
                }

                /**
                 * A real Phnom Penh mini-mart (ហាងលក់ទំនិញ) carries the same
                 * branded packaged goods as any convenience store, plus the Khmer
                 * pantry staples every household buys there — prahok, fish sauce,
                 * jasmine rice, palm sugar, kroeung. That "Pantry Staples" category
                 * is what makes this feel like an actual Cambodian shop and not a
                 * generic international mini-mart.
                 */
                private static SeedPlan mart() {
                        Map<String, String> categoryKm = new HashMap<>();
                        categoryKm.put("Pantry Staples", "គ្រឿងទេស និងអាហារគោល");
                        categoryKm.put("Packaged Foods", "អាហារវេចខ្ចប់");
                        categoryKm.put("Drinks", "ភេសជ្ជៈ");
                        categoryKm.put("Household", "សម្ភារៈប្រើប្រាស់");
                        categoryKm.put("Personal Care", "ថែទាំផ្ទាល់ខ្លួន");
                        List<String> categories = List.of("Pantry Staples", "Packaged Foods", "Drinks", "Household", "Personal Care");
                        List<SeedProduct> products = new ArrayList<>();
                        products.add(new SeedProduct("MT-PS-001", "880300001", "Fermented Fish Paste", "ប្រហុក", "Pantry Staples",
                                        new BigDecimal("6500"), new BigDecimal("9500")));
                        products.add(new SeedProduct("MT-PS-002", "880300002", "Fish Sauce 750ml", "ទឹកត្រី ៧៥០មល", "Pantry Staples",
                                        new BigDecimal("3200"), new BigDecimal("4800")));
                        products.add(new SeedProduct("MT-PS-003", "880300003", "Jasmine Rice 5kg", "អង្ករក្រអូប ៥គក", "Pantry Staples",
                                        new BigDecimal("13000"), new BigDecimal("16500")));
                        products.add(new SeedProduct("MT-PS-004", "880300004", "Palm Sugar", "ស្ករត្នោត", "Pantry Staples",
                                        new BigDecimal("4500"), new BigDecimal("6500")));
                        products.add(new SeedProduct("MT-PF-001", "880300005", "Instant Noodles 6 Pack", "មីកញ្ចប់ ៦", "Packaged Foods",
                                        new BigDecimal("2800"), new BigDecimal("4200")));
                        products.add(new SeedProduct("MT-PF-002", "880300006", "Butter Crackers", "នំបុ័ងប្រៃ", "Packaged Foods",
                                        new BigDecimal("1500"), new BigDecimal("2600")));
                        products.add(new SeedProduct("MT-DR-001", "880300007", "Cola 1.5L", "កូកា ១.៥លីត្រ", "Drinks",
                                        new BigDecimal("3200"), new BigDecimal("4700")));
                        products.add(new SeedProduct("MT-DR-002", "880300008", "Energy Drink Can", "ភេសជ្ជៈកម្លាំង", "Drinks",
                                        new BigDecimal("1800"), new BigDecimal("2900")));
                        products.add(new SeedProduct("MT-HH-001", "880300009", "Dishwashing Liquid", "សាប៊ូលាងចាន", "Household",
                                        new BigDecimal("4200"), new BigDecimal("6500")));
                        products.add(new SeedProduct("MT-HH-002", "880300010", "Laundry Powder 900g", "ម្សៅបោកខោអាវ ៩០០ក្រាម", "Household",
                                        new BigDecimal("3900"), new BigDecimal("5900")));
                        products.add(new SeedProduct("MT-PC-001", "880300011", "Shampoo 340ml", "សាប៊ូកក់សក់ ៣៤០មល", "Personal Care",
                                        new BigDecimal("4600"), new BigDecimal("7200")));
                        products.add(new SeedProduct("MT-PC-002", "880300012", "Toothpaste Family Size", "ថ្នាំដុសធ្មេញគ្រួសារ", "Personal Care",
                                        new BigDecimal("2500"), new BigDecimal("3900")));
                        return new SeedPlan(categories, categoryKm, products);
                }

                private static SeedPlan bakery() {
                        Map<String, String> categoryKm = new HashMap<>();
                        categoryKm.put("Bread", "នំប៉័ង");
                        categoryKm.put("Pastries", "កុម្មង់");
                        categoryKm.put("Cakes", "នំខេក");
                        categoryKm.put("Ingredients", "គ្រឿងផ្សំ");
                        List<String> categories = List.of("Bread", "Pastries", "Cakes", "Ingredients");
                        List<SeedProduct> products = new ArrayList<>();
                        products.add(new SeedProduct("BK-BR-001", "880400001", "Milk Bread Loaf", "នំប៉័ងទឹកដោះគោ", "Bread",
                                        new BigDecimal("2800"), new BigDecimal("5500")));
                        products.add(new SeedProduct("BK-BR-002", "880400002", "Garlic Bread", "នំប៉័ងខ្ទឹម", "Bread",
                                        new BigDecimal("2400"), new BigDecimal("5000")));
                        products.add(new SeedProduct("BK-PS-001", "880400003", "Chocolate Danish", "ដាណឹសសូកូឡា", "Pastries",
                                        new BigDecimal("2600"), new BigDecimal("5200")));
                        products.add(new SeedProduct("BK-PS-002", "880400004", "Egg Tart", "តាតពងមាន់", "Pastries",
                                        new BigDecimal("2200"), new BigDecimal("4500")));
                        products.add(new SeedProduct("BK-CK-001", "880400005", "Vanilla Celebration Cake", "នំខេកវ៉ានីឡា", "Cakes",
                                        new BigDecimal("18000"), new BigDecimal("32000")));
                        products.add(new SeedProduct("BK-CK-002", "880400006", "Chocolate Roll Cake", "នំរូលសូកូឡា", "Cakes",
                                        new BigDecimal("9500"), new BigDecimal("18000")));
                        products.add(new SeedProduct("BK-IG-001", "880400007", "Bread Flour 25kg", "ម្សៅនំប៉័ង ២៥គក", "Ingredients",
                                        new BigDecimal("62000"), new BigDecimal("74000")));
                        products.add(new SeedProduct("BK-IG-002", "880400008", "Salted Butter Block", "ប៊ឺប្រៃ", "Ingredients",
                                        new BigDecimal("14500"), new BigDecimal("17800")));
                        return new SeedPlan(categories, categoryKm, products);
                }

                private static SeedPlan salon() {
                        Map<String, String> categoryKm = new HashMap<>();
                        categoryKm.put("Hair Services", "សេវាកម្មសក់");
                        categoryKm.put("Spa Services", "សេវាកម្មស្ប៉ា");
                        categoryKm.put("Retail Products", "ផលិតផលលក់រាយ");
                        categoryKm.put("Packages", "កញ្ចប់សេវាកម្ម");
                        List<String> categories = List.of("Hair Services", "Spa Services", "Retail Products", "Packages");
                        List<SeedProduct> products = new ArrayList<>();
                        products.add(new SeedProduct("SL-HS-001", "880500001", "Women Haircut", "កាត់សក់ស្ត្រី", "Hair Services",
                                        new BigDecimal("8000"), new BigDecimal("15000")));
                        products.add(new SeedProduct("SL-HS-002", "880500002", "Hair Color Service", "លាបពណ៌សក់", "Hair Services",
                                        new BigDecimal("18000"), new BigDecimal("38000")));
                        products.add(new SeedProduct("SL-SP-001", "880500003", "Foot Spa", "ស្ប៉ាជើង", "Spa Services",
                                        new BigDecimal("12000"), new BigDecimal("25000")));
                        products.add(new SeedProduct("SL-SP-002", "880500004", "Facial Treatment", "ថែរក្សាមុខ", "Spa Services",
                                        new BigDecimal("15000"), new BigDecimal("32000")));
                        products.add(new SeedProduct("SL-RP-001", "880500005", "Repair Shampoo", "សាប៊ូសក់ជួសជុល", "Retail Products",
                                        new BigDecimal("7200"), new BigDecimal("14000")));
                        products.add(new SeedProduct("SL-RP-002", "880500006", "Hair Serum", "សេរ៉ូមសក់", "Retail Products",
                                        new BigDecimal("6500"), new BigDecimal("13000")));
                        products.add(new SeedProduct("SL-PK-001", "880500007", "Haircut and Wash Package", "កញ្ចប់កាត់សក់និងលាង", "Packages",
                                        new BigDecimal("11000"), new BigDecimal("22000")));
                        products.add(new SeedProduct("SL-PK-002", "880500008", "Bridal Makeup Package", "កញ្ចប់តុបតែងមង្គលការ", "Packages",
                                        new BigDecimal("50000"), new BigDecimal("95000")));
                        return new SeedPlan(categories, categoryKm, products);
                }

                private static SeedPlan meatballRetail() {
                        Map<String, String> categoryKm = new HashMap<>();
                        categoryKm.put("Meatballs", "ប្រហិត");
                        categoryKm.put("Soup & Noodles", "ស៊ុប និងមី");
                        categoryKm.put("Drinks", "ភេសជ្ជៈ");
                        categoryKm.put("Combo Sets", "ឈុតកុម្ម៉ូ");
                        List<String> categories = List.of("Meatballs", "Soup & Noodles", "Drinks", "Combo Sets");
                        List<SeedProduct> products = new ArrayList<>();
                        products.add(new SeedProduct("MB-RTL-001", "886000001", "Fried Beef Meatball Stick", "ប្រហិតគោចៀន", "Meatballs",
                                        new BigDecimal("2500"), new BigDecimal("5000")));
                        products.add(new SeedProduct("MB-RTL-002", "886000002", "Cheese Meatball Stick", "ប្រហិតឈីស", "Meatballs",
                                        new BigDecimal("3000"), new BigDecimal("6000")));
                        products.add(new SeedProduct("MB-RTL-003", "886000003", "Spicy Fish Ball Cup", "ប្រហិតត្រីហឹរ", "Meatballs",
                                        new BigDecimal("2800"), new BigDecimal("5500")));
                        products.add(new SeedProduct("MB-SNP-001", "886000004", "Meatball Noodle Soup", "មីស៊ុបប្រហិត", "Soup & Noodles",
                                        new BigDecimal("5000"), new BigDecimal("10000")));
                        products.add(new SeedProduct("MB-SNP-002", "886000005", "Dry Noodles with Meatballs", "មីគោកប្រហិត", "Soup & Noodles",
                                        new BigDecimal("5200"), new BigDecimal("10500")));
                        products.add(new SeedProduct("MB-DRK-001", "886000006", "Iced Lemon Tea", "តែលេមុនត្រជាក់", "Drinks",
                                        new BigDecimal("1800"), new BigDecimal("4000")));
                        products.add(new SeedProduct("MB-DRK-002", "886000007", "Soy Milk", "ទឹកសណ្តែក", "Drinks",
                                        new BigDecimal("1500"), new BigDecimal("3500")));
                        products.add(new SeedProduct("MB-CMB-001", "886000008", "Snack Combo Set", "ឈុតប្រហិតសម្រន់", "Combo Sets",
                                        new BigDecimal("6500"), new BigDecimal("12000")));
                        return new SeedPlan(categories, categoryKm, products);
                }

                private static SeedPlan wholesale() {
                        Map<String, String> categoryKm = new HashMap<>();
                        categoryKm.put("Bulk Meatballs", "ប្រហិតដុំធំ");
                        categoryKm.put("Frozen Goods", "ទំនិញកក");
                        categoryKm.put("Packaging", "សម្ភារៈវេចខ្ចប់");
                        categoryKm.put("Distributor Packs", "កញ្ចប់ចែកចាយ");
                        List<String> categories = List.of("Bulk Meatballs", "Frozen Goods", "Packaging", "Distributor Packs");
                        List<SeedProduct> products = new ArrayList<>();
                        products.add(new SeedProduct("WS-BLK-001", "887000001", "Beef Meatball 5kg Box", "ប្រហិតគោ ៥គក", "Bulk Meatballs",
                                        new BigDecimal("65000"), new BigDecimal("85000")));
                        products.add(new SeedProduct("WS-BLK-002", "887000002", "Fish Ball 5kg Box", "ប្រហិតត្រី ៥គក", "Bulk Meatballs",
                                        new BigDecimal("58000"), new BigDecimal("76000")));
                        products.add(new SeedProduct("WS-FRZ-001", "887000003", "Frozen Meatball Pack 1kg", "ប្រហិតកក ១គក", "Frozen Goods",
                                        new BigDecimal("11000"), new BigDecimal("15000")));
                        products.add(new SeedProduct("WS-FRZ-002", "887000004", "Frozen Fish Ball Pack 1kg", "ប្រហិតត្រីកក ១គក", "Frozen Goods",
                                        new BigDecimal("9800"), new BigDecimal("13500")));
                        products.add(new SeedProduct("WS-PKG-001", "887000005", "Vacuum Bag 100pcs", "ថង់វ៉ាគ្យូម ១០០", "Packaging",
                                        new BigDecimal("12000"), new BigDecimal("16000")));
                        products.add(new SeedProduct("WS-PKG-002", "887000006", "Carton Box Small", "ប្រអប់កាតុងតូច", "Packaging",
                                        new BigDecimal("2500"), new BigDecimal("4000")));
                        products.add(new SeedProduct("WS-DST-001", "887000007", "Retailer Starter Pack", "កញ្ចប់ចាប់ផ្តើមអ្នកលក់", "Distributor Packs",
                                        new BigDecimal("90000"), new BigDecimal("120000")));
                        products.add(new SeedProduct("WS-DST-002", "887000008", "Wholesale Partner Pack", "កញ្ចប់ដៃគូលក់ដុំ", "Distributor Packs",
                                        new BigDecimal("140000"), new BigDecimal("185000")));
                        return new SeedPlan(categories, categoryKm, products);
                }

                private static SeedPlan production() {
                        Map<String, String> categoryKm = new HashMap<>();
                        categoryKm.put("Raw Materials", "វត្ថុធាតុដើម");
                        categoryKm.put("Seasonings & Mixes", "គ្រឿងផ្សំ និងលាយ");
                        categoryKm.put("Finished Goods", "ផលិតផលសម្រេច");
                        categoryKm.put("Packaging", "សម្ភារៈវេចខ្ចប់");
                        List<String> categories = List.of("Raw Materials", "Seasonings & Mixes", "Finished Goods", "Packaging");
                        List<SeedProduct> products = new ArrayList<>();
                        products.add(new SeedProduct("MB-RAW-001", "885100001", "Beef", "សាច់គោ", "Raw Materials",
                                        new BigDecimal("40000"), new BigDecimal("0"))
                                        .withFlags(false, true, true, "INGREDIENT")
                                        .withUnits("KG", "KG", "KG")
                                        .withLowStockThreshold("8")
                                        .withInitialStock("40"));
                        products.add(new SeedProduct("MB-RAW-002", "885100002", "Tapioca Starch", "ម្សៅតាព្យូកា", "Seasonings & Mixes",
                                        new BigDecimal("12000"), new BigDecimal("0"))
                                        .withFlags(false, true, true, "INGREDIENT")
                                        .withUnits("KG", "KG", "KG")
                                        .withLowStockThreshold("3")
                                        .withInitialStock("10"));
                        products.add(new SeedProduct("MB-RAW-003", "885100003", "Garlic", "ខ្ទឹម", "Seasonings & Mixes",
                                        new BigDecimal("9000"), new BigDecimal("0"))
                                        .withFlags(false, true, true, "INGREDIENT")
                                        .withUnits("KG", "KG", "KG")
                                        .withLowStockThreshold("1")
                                        .withInitialStock("5"));
                        products.add(new SeedProduct("MB-RAW-004", "885100004", "Sugar", "ស្ករ", "Seasonings & Mixes",
                                        new BigDecimal("5000"), new BigDecimal("0"))
                                        .withFlags(false, true, true, "INGREDIENT")
                                        .withUnits("KG", "KG", "KG")
                                        .withLowStockThreshold("1")
                                        .withInitialStock("4"));
                        products.add(new SeedProduct("MB-RAW-005", "885100005", "Salt", "អំបិល", "Seasonings & Mixes",
                                        new BigDecimal("3000"), new BigDecimal("0"))
                                        .withFlags(false, true, true, "INGREDIENT")
                                        .withUnits("KG", "KG", "KG")
                                        .withLowStockThreshold("1")
                                        .withInitialStock("3"));
                        products.add(new SeedProduct("MB-RAW-006", "885100006", "Black Pepper", "ម្រេចខ្មៅ", "Seasonings & Mixes",
                                        new BigDecimal("25000"), new BigDecimal("0"))
                                        .withFlags(false, true, true, "INGREDIENT")
                                        .withUnits("KG", "KG", "KG")
                                        .withLowStockThreshold("0.5")
                                        .withInitialStock("1"));
                        products.add(new SeedProduct("MB-RAW-007", "885100007", "Ice Water", "ទឹកកក", "Raw Materials",
                                        new BigDecimal("1200"), new BigDecimal("0"))
                                        .withFlags(false, true, true, "INGREDIENT")
                                        .withUnits("KG", "KG", "KG")
                                        .withLowStockThreshold("2")
                                        .withInitialStock("15"));
                        products.add(new SeedProduct("MB-PKG-001", "885100008", "1kg Clear Bag", "ថង់ថ្លា ១គក", "Packaging",
                                        new BigDecimal("350"), new BigDecimal("0"))
                                        .withFlags(false, true, true, "INGREDIENT")
                                        .withUnits("EACH", "EACH", "EACH")
                                        .withLowStockThreshold("50")
                                        .withInitialStock("300"));
                        products.add(new SeedProduct("MB-FIN-001", "885100009", "Beef Meatball 1kg Pack", "ប្រហិតសាច់គោ ១គក", "Finished Goods",
                                        new BigDecimal("14000"), new BigDecimal("18000"))
                                        .withFlags(true, false, true, "STOCK_ITEM")
                                        .withUnits("PACK", "PACK", "PACK")
                                        .withLowStockThreshold("10")
                                        .withInitialStock("0"));
                        return new SeedPlan(categories, categoryKm, products);
                }
        }

        private static final class SeedProduct {
                private final String sku;
                private final String barcode;
                private final String nameEn;
                private final String nameKm;
                private final String categoryNameEn;
                private final BigDecimal cost;
                private final BigDecimal price;
                private boolean sellable = true;
                private boolean purchasable = true;
                private boolean trackInventory = true;
                private String productType = "STOCK_ITEM";
                private BigDecimal lowStockThreshold = new BigDecimal("5.00");
                private String saleUnitCode = "EACH";
                private String purchaseUnitCode = "EACH";
                private String stockUnitCode = "EACH";
                private BigDecimal initialStock;

                private SeedProduct(String sku, String barcode, String nameEn, String nameKm, String categoryNameEn,
                                BigDecimal cost, BigDecimal price) {
                        this.sku = sku;
                        this.barcode = barcode;
                        this.nameEn = nameEn;
                        this.nameKm = nameKm;
                        this.categoryNameEn = categoryNameEn;
                        this.cost = cost;
                        this.price = price;
                }

                private SeedProduct withFlags(boolean sellable, boolean purchasable, boolean trackInventory, String productType) {
                        this.sellable = sellable;
                        this.purchasable = purchasable;
                        this.trackInventory = trackInventory;
                        this.productType = productType;
                        return this;
                }

                private SeedProduct withUnits(String saleUnitCode, String purchaseUnitCode, String stockUnitCode) {
                        this.saleUnitCode = saleUnitCode;
                        this.purchaseUnitCode = purchaseUnitCode;
                        this.stockUnitCode = stockUnitCode;
                        return this;
                }

                private SeedProduct withLowStockThreshold(String lowStockThreshold) {
                        this.lowStockThreshold = new BigDecimal(lowStockThreshold);
                        return this;
                }

                private SeedProduct withInitialStock(String initialStock) {
                        this.initialStock = new BigDecimal(initialStock);
                        return this;
                }
        }

        private void applyImages(Product product, ProductDtos.ProductRequest request) {
                product.getImages().clear();
                if (request.getImages() != null && !request.getImages().isEmpty()) {
                        for (ProductDtos.ProductImageRequest imageReq : request.getImages()) {
                                if (imageReq.getUrl() == null || imageReq.getUrl().isBlank())
                                        continue;
                                ProductImage image = new ProductImage();
                                image.setProduct(product);
                                image.setUrl(imageReq.getUrl());
                                image.setPrimaryImage(imageReq.isPrimary());
                                product.getImages().add(image);
                                if (imageReq.isPrimary()) {
                                        product.setImageUrl(imageReq.getUrl());
                                }
                        }
                        return;
                }

                if (request.getImageUrl() != null && !request.getImageUrl().isBlank()) {
                        ProductImage image = new ProductImage();
                        image.setProduct(product);
                        image.setUrl(request.getImageUrl());
                        image.setPrimaryImage(true);
                        product.getImages().add(image);
                }
        }
}
