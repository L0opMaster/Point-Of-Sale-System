package com.kaknnea.pos.service;

import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.StockItem;
import com.kaknnea.pos.domain.StockMovement;
import com.kaknnea.pos.domain.InventorySnapshot;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.dto.InventoryDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.InventorySnapshotRepository;
import com.kaknnea.pos.repository.ProductRepository;
import com.kaknnea.pos.repository.StoreRepository;
import com.kaknnea.pos.repository.StockItemRepository;
import com.kaknnea.pos.repository.StockMovementRepository;
import com.kaknnea.pos.repository.UserRepository;
import com.kaknnea.pos.util.SecurityUtil;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.math.BigDecimal;
import java.time.Instant;
import java.util.List;
import java.util.stream.Collectors;

@Service
public class InventoryService {
    private final StockItemRepository stockItemRepository;
    private final StockMovementRepository stockMovementRepository;
    private final ProductRepository productRepository;
    private final StoreRepository storeRepository;
    private final AuditService auditService;
    private final UserRepository userRepository;
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private StockBatchService stockBatchService;
    private final InventorySnapshotRepository inventorySnapshotRepository;

    public InventoryService(StockItemRepository stockItemRepository,
            StockMovementRepository stockMovementRepository,
            ProductRepository productRepository,
            StoreRepository storeRepository,
            AuditService auditService,
            UserRepository userRepository,
            InventorySnapshotRepository inventorySnapshotRepository) {
        this.stockItemRepository = stockItemRepository;
        this.stockMovementRepository = stockMovementRepository;
        this.productRepository = productRepository;
        this.storeRepository = storeRepository;
        this.auditService = auditService;
        this.userRepository = userRepository;
        this.inventorySnapshotRepository = inventorySnapshotRepository;
    }

    @Transactional(readOnly = true)
    public List<InventoryDtos.StockResponse> listStocks(Long storeId) {
        return resolveStockItems(storeId).stream().map(this::toStockResponse).collect(Collectors.toList());
    }

    @Transactional
    public InventoryDtos.StockResponse stockIn(InventoryDtos.StockInRequest request) {
        BigDecimal quantity = request.getQuantity();
        if (quantity == null || quantity.compareTo(BigDecimal.ZERO) <= 0) {
            throw new ApiException("Stock-in quantity must be greater than zero");
        }
        // A user-entered quantity has at most 3 decimals and must fit a stock row; the unit's whole-number rule follows.
        QuantityMath.requireStockMovementQuantity(quantity, "Stock-in quantity", true);
        Store store = resolveStore(request.getStoreId());
        Product product = lockTrackedProduct(request.getProductId());
        QuantityMath.requireUnitQuantity(quantity, "Stock-in quantity", ProductUnitRules.stockAllowsFraction(product));
        StockItem item = stockItemRepository.findByProductIdAndStoreIdForUpdate(product.getId(), store.getId())
                .orElseGet(() -> newStockItem(product, store));
        item.setQuantity(item.getQuantity().add(quantity));
        StockItem saved = stockItemRepository.save(item);
        if (stockBatchService != null) {
            stockBatchService.receiveIfTrackedOrSpecified(store, product, quantity, null, null, null, product.getCost());
        }
        StockMovement movement = new StockMovement();
        movement.setProduct(product);
        movement.setStore(store);
        movement.setMovementType("STOCK_IN");
        movement.setQuantity(quantity);
        movement.setReason(request.getReason());
        movement.setCreatedBy(SecurityUtil.currentUsername());
        stockMovementRepository.save(movement);
        var actor = userRepository.findByEmail(SecurityUtil.currentUsername()).orElse(null);
        if (actor != null) {
            auditService.log(actor, "STOCK_IN", "StockItem", String.valueOf(saved.getId()), null, saved);
        }
        return toStockResponse(saved);
    }

    @Transactional
    public InventoryDtos.StockResponse adjust(InventoryDtos.StockAdjustRequest request) {
        BigDecimal delta = request.getQuantity();
        if (delta == null || delta.compareTo(BigDecimal.ZERO) == 0) {
            throw new ApiException("Adjustment quantity cannot be zero");
        }
        QuantityMath.requireStockMovementQuantity(delta, "Adjustment quantity", true);
        Store store = resolveStore(request.getStoreId());
        Product product = lockTrackedProduct(request.getProductId());
        QuantityMath.requireUnitQuantity(delta, "Adjustment quantity", ProductUnitRules.stockAllowsFraction(product));
        StockItem existing = stockItemRepository.findByProductIdAndStoreIdForUpdate(product.getId(), store.getId())
                .orElse(null);
        BigDecimal current = existing == null ? BigDecimal.ZERO : existing.getQuantity();
        BigDecimal newQty = current.add(delta);
        // A manual adjustment can never leave stock below zero, whatever the role.
        if (newQty.compareTo(BigDecimal.ZERO) < 0) {
            throw new ApiException("Negative stock not allowed");
        }
        StockItem item = existing != null ? existing : newStockItem(product, store);
        item.setQuantity(newQty);
        StockItem saved = stockItemRepository.save(item);
        if (stockBatchService != null) {
            stockBatchService.adjustIfTracked(store, product, delta, request.getReason());
        }
        StockMovement movement = new StockMovement();
        movement.setProduct(product);
        movement.setStore(store);
        movement.setMovementType("ADJUSTMENT");
        movement.setQuantity(delta);
        movement.setReason(request.getReason());
        movement.setCreatedBy(SecurityUtil.currentUsername());
        stockMovementRepository.save(movement);
        var actor = userRepository.findByEmail(SecurityUtil.currentUsername()).orElse(null);
        if (actor != null) {
            auditService.log(actor, "STOCK_ADJUST", "StockItem", String.valueOf(saved.getId()), null, saved);
        }
        return toStockResponse(saved);
    }

    /**
     * Locks the product row, then checks it is inventory-tracked. Taking the product lock first serialises every
     * stock-in/adjust of the same product, so a missing (store, product) stock row is created by exactly one request.
     */
    private Product lockTrackedProduct(Long productId) {
        Product product = productRepository.findByIdForUpdate(productId)
                .orElseThrow(() -> new ApiException("Product not found"));
        if (!product.isTrackInventory()) {
            throw new ApiException("Product is not inventory tracked");
        }
        return product;
    }

    private StockItem newStockItem(Product product, Store store) {
        StockItem s = new StockItem();
        s.setProduct(product);
        s.setStore(store);
        s.setQuantity(BigDecimal.ZERO);
        s.setLowStockThreshold(product.getLowStockThreshold());
        return s;
    }

    @Transactional(readOnly = true)
    public InventoryDtos.StockValuationResponse valuation(Long storeId) {
        return valuationOf(resolveStockItems(storeId));
    }

    /** The valuation of exactly these stores (an empty set gives an empty valuation, never "everything"). */
    @Transactional(readOnly = true)
    public InventoryDtos.StockValuationResponse valuationForStores(java.util.Collection<Long> storeIds) {
        return valuationOf(storeIds == null || storeIds.isEmpty() ? List.of() : stockItemRepository.findAllByStoreIdIn(storeIds));
    }

    private InventoryDtos.StockValuationResponse valuationOf(List<StockItem> stockItems) {
        // Use StockItem entities directly to avoid an N+1 re-fetch of Product per item
        BigDecimal total = stockItems.stream()
                .map(item -> {
                    BigDecimal cost = item.getProduct().getCost();
                    if (cost == null) return BigDecimal.ZERO;
                    return cost.multiply(item.getQuantity());
                })
                .reduce(BigDecimal.ZERO, BigDecimal::add);
        List<InventoryDtos.StockResponse> items = stockItems.stream()
                .map(this::toStockResponse).collect(Collectors.toList());
        InventoryDtos.StockValuationResponse resp = new InventoryDtos.StockValuationResponse();
        resp.setItems(items);
        resp.setTotalValue(total);
        resp.setValuedAt(Instant.now().toString());
        return resp;
    }

    @Transactional(readOnly = true)
    public List<InventoryDtos.StockMovementResponse> movements(Long storeId) {
        // Cap at 500 most-recent movements to prevent full-table load; callers should paginate
        List<StockMovement> source = storeId != null
                ? stockMovementRepository.findAllByStoreIdOrderByCreatedAtDesc(storeId)
                : stockMovementRepository.findTop500ByOrderByCreatedAtDesc();
        return source.stream().map(m -> {
            InventoryDtos.StockMovementResponse resp = new InventoryDtos.StockMovementResponse();
            resp.setId(m.getId());
            resp.setProductId(m.getProduct().getId());
            resp.setProductNameEn(m.getProduct().getNameEn());
            resp.setStoreName(m.getStore() != null ? m.getStore().getName() : null);
            resp.setStoreId(m.getStore() != null ? m.getStore().getId() : null);
            resp.setMovementType(normalizeMovementType(m.getMovementType()));
            resp.setQuantity(m.getQuantity());
            resp.setReason(m.getReason());
            resp.setCreatedBy(m.getCreatedBy());
            resp.setCreatedAt(m.getCreatedAt());
            return resp;
        }).collect(Collectors.toList());
    }

    private InventoryDtos.StockResponse toStockResponse(StockItem item) {
        InventoryDtos.StockResponse resp = new InventoryDtos.StockResponse();
        resp.setId(item.getId());
        resp.setProductId(item.getProduct().getId());
        resp.setProductNameEn(item.getProduct().getNameEn());
        resp.setProductNameKm(item.getProduct().getNameKm());
        resp.setProductCode(item.getProduct().getSku());
        resp.setQuantity(item.getQuantity());
        resp.setLowStockThreshold(item.getLowStockThreshold());
        BigDecimal unitCost = item.getProduct().getCost() == null ? BigDecimal.ZERO : item.getProduct().getCost();
        resp.setUnitCost(unitCost);
        resp.setTotalValue(unitCost.multiply(item.getQuantity() == null ? BigDecimal.ZERO : item.getQuantity()));
        resp.setStoreId(item.getStore().getId());
        resp.setStoreName(item.getStore().getName());
        resp.setUpdatedAt(item.getUpdatedAt());
        resp.setStockUnitCode(
                item.getProduct().getStockUnit() != null ? item.getProduct().getStockUnit().getCode() : "EACH");
        return resp;
    }

    @Transactional(readOnly = true)
    public List<InventoryDtos.InventoryCountEntryResponse> listCountEntries(java.time.LocalDate snapshotDate,
            Long storeId) {
        return inventorySnapshotRepository
                .findAllBySnapshotDateAndStoreIdOrderByProduct_NameEnAsc(snapshotDate, storeId)
                .stream()
                .map(this::toCountEntryResponse)
                .toList();
    }

    private InventoryDtos.InventoryCountEntryResponse toCountEntryResponse(InventorySnapshot snapshot) {
        InventoryDtos.InventoryCountEntryResponse response = new InventoryDtos.InventoryCountEntryResponse();
        response.setSnapshotId(snapshot.getId());
        response.setProductId(snapshot.getProduct().getId());
        response.setProductNameEn(snapshot.getProduct().getNameEn());
        response.setProductNameKm(snapshot.getProduct().getNameKm());
        response.setExpectedQuantity(snapshot.getQuantity());
        response.setExpectedAtCount(snapshot.getExpectedAtCount());
        response.setCountedQuantity(snapshot.getCountedQuantity());
        response.setCountedAt(snapshot.getCountedAt());
        response.setCountedBy(snapshot.getCountedBy() != null ? snapshot.getCountedBy().getFullName() : null);
        response.setVarianceQuantity(snapshot.getVarianceQuantity());
        response.setAppliedVariance(snapshot.getAppliedVariance());
        response.setPostedAt(snapshot.getPostedAt());
        response.setPostedBy(snapshot.getPostedBy() != null ? snapshot.getPostedBy().getFullName() : null);
        response.setCountStatus(snapshot.getCountStatus());
        response.setNotes(snapshot.getNotes());
        return response;
    }

    /**
     * Submits the physical count of one line. The count is a frozen event: under the same Product -> StockItem locks
     * every stock mutation takes, the stock row is read, and that quantity IS the system stock at {@code counted_at}
     * (anything committed earlier is in it, anything later has to wait for this transaction). It is stored as
     * {@code expected_at_count}, and {@code variance_quantity = counted - expected_at_count} is fixed from then on.
     *
     * <p>The expected quantity is deliberately NOT rebuilt as "snapshot quantity + movements since the snapshot":
     * stock_movements.created_at is a one-second TIMESTAMP, so a movement in the snapshot's second cannot be placed
     * before or after it, and the sum would also depend on every writer having booked a faithful signed movement. The
     * locked stock row has neither problem.
     */
    @Transactional
    public InventoryDtos.InventoryCountEntryResponse recordCount(InventoryDtos.InventoryCountEntryRequest request) {
        // Lock order: count line -> Product -> StockItem (postCount takes the same order). Locked read, then the state
        // check: a post running at the same time cannot slip in between the check and the write.
        InventorySnapshot snapshot = inventorySnapshotRepository.findByIdForUpdate(request.getSnapshotId())
                .orElseThrow(() -> new ApiException("Inventory snapshot not found"));
        if (snapshot.getPostedAt() != null || "POSTED".equals(snapshot.getCountStatus())) {
            throw new ApiException("This count line is already posted and can no longer be edited");
        }
        if (request.getCountedQuantity().compareTo(BigDecimal.ZERO) < 0) {
            throw new ApiException("Counted quantity cannot be negative");
        }
        QuantityMath.requireStockMovementQuantity(request.getCountedQuantity(), "Counted quantity",
                ProductUnitRules.stockAllowsFraction(snapshot.getProduct()));
        if (snapshot.getStore() == null || !snapshot.getStore().getId().equals(request.getStoreId())) {
            throw new ApiException("Inventory snapshot does not belong to the requested store");
        }
        if (!snapshot.getSnapshotDate().equals(request.getSnapshotDate())) {
            throw new ApiException("Inventory snapshot does not belong to the requested date");
        }
        Long productId = snapshot.getProduct().getId();
        productRepository.findByIdForUpdate(productId).orElseThrow(() -> new ApiException("Product not found"));
        StockItem stockItem = stockItemRepository.findByProductIdAndStoreIdForUpdate(productId, snapshot.getStore().getId())
                .orElseThrow(() -> new ApiException("Stock item not found for counted product"));

        BigDecimal previousCounted = snapshot.getCountedQuantity();
        BigDecimal previousExpected = snapshot.getExpectedAtCount();
        BigDecimal previousVariance = snapshot.getVarianceQuantity();
        User actor = userRepository.findByEmail(SecurityUtil.currentUsername()).orElse(null);
        Instant countedAt = Instant.now(); // taken while the locks are held
        BigDecimal expected = stockItem.getQuantity();

        snapshot.setCountedQuantity(request.getCountedQuantity());
        snapshot.setCountedAt(countedAt);
        snapshot.setCountedBy(actor);
        snapshot.setExpectedAtCount(expected);
        snapshot.setVarianceQuantity(request.getCountedQuantity().subtract(expected));
        snapshot.setCountStatus("COUNTED");
        snapshot.setNotes(request.getNotes());
        InventorySnapshot saved = inventorySnapshotRepository.save(snapshot);

        if (actor != null) {
            java.util.Map<String, Object> before = new java.util.LinkedHashMap<>();
            before.put("countedQuantity", previousCounted);
            before.put("expectedAtCount", previousExpected);
            before.put("varianceQuantity", previousVariance);
            java.util.Map<String, Object> after = new java.util.LinkedHashMap<>();
            after.put("snapshotId", saved.getId());
            after.put("productId", productId);
            after.put("storeId", saved.getStore().getId());
            after.put("snapshotQuantity", saved.getQuantity());
            after.put("countedQuantity", saved.getCountedQuantity());
            after.put("expectedAtCount", saved.getExpectedAtCount());
            after.put("varianceQuantity", saved.getVarianceQuantity());
            after.put("countedAt", countedAt.toString());
            after.put("countedBy", actor.getEmail());
            auditService.log(actor, "INVENTORY_COUNT_ENTRY", "InventorySnapshot", String.valueOf(saved.getId()), before, after);
        }
        return toCountEntryResponse(saved);
    }

    /**
     * Posts every counted, not yet posted line of a store and date: the frozen variance is ADDED to the current stock
     * (stock = live + applied_variance), so sales, refunds, stock-ins and adjustments made since the physical count are
     * kept. The count lines are locked first (a second post waits, then finds them posted), then each product in
     * ascending id order: Product -> StockItem -> COUNT movement. All or nothing.
     */
    @Transactional
    public InventoryDtos.InventoryCountPostResponse postCount(InventoryDtos.InventoryCountPostRequest request) {
        Store store = storeRepository.findById(request.getStoreId())
                .orElseThrow(() -> new ApiException("Store not found"));
        // Lock every count line of this store and date FIRST, and only then look at their posted state: a concurrent
        // post waits here, and when it gets the rows it sees them posted and skips them (no second COUNT movement, no
        // overwritten metadata). Nothing but count posting / entry touches these rows, so locking them before
        // Product -> StockItem -> StockMovement cannot form a cycle with the stock paths.
        List<InventorySnapshot> locked = inventorySnapshotRepository
                .findAllBySnapshotDateAndStoreIdForUpdate(request.getSnapshotDate(), request.getStoreId());
        List<InventorySnapshot> toPost = new java.util.ArrayList<>();
        for (InventorySnapshot snapshot : locked) {
            if (snapshot.getCountedQuantity() == null || snapshot.getPostedAt() != null
                    || "POSTED".equals(snapshot.getCountStatus())) {
                continue; // not counted yet, or already posted (re-checked under the row lock)
            }
            if (snapshot.getCountedQuantity().compareTo(BigDecimal.ZERO) < 0) {
                throw new ApiException("Counted quantity cannot be negative");
            }
            if (snapshot.getCountedAt() == null || snapshot.getExpectedAtCount() == null) {
                // Entered before the hybrid count model: nothing records what the system held when it was counted, and
                // that is not reconstructed here. Re-entering the line (still allowed while COUNTED) freezes it properly.
                throw new ApiException("Count line for " + snapshot.getProduct().getNameEn()
                        + " was entered before expected-at-count was recorded; please enter its count again before posting");
            }
            toPost.add(snapshot);
        }
        // Deterministic product order (not product name) for the Product -> StockItem locks.
        toPost.sort(java.util.Comparator.comparing((InventorySnapshot x) -> x.getProduct().getId()).thenComparing(InventorySnapshot::getId));
        User actor = userRepository.findByEmail(SecurityUtil.currentUsername()).orElse(null);
        boolean isOwner = com.kaknnea.pos.util.RoleUtil.hasRole("OWNER") || com.kaknnea.pos.util.RoleUtil.hasRole("SUPER_ADMIN");
        if (!isOwner && actor != null) {
            for (InventorySnapshot snapshot : toPost) {
                if (snapshot.getCountedBy() != null && snapshot.getCountedBy().getId().equals(actor.getId())) {
                    throw new org.springframework.security.access.AccessDeniedException(
                            "Separation of duties: another manager or owner must post a physical stock count you entered");
                }
            }
        }
        int itemsPosted = 0;
        int variancesApplied = 0;
        for (InventorySnapshot snapshot : toPost) {
            Long productId = snapshot.getProduct().getId();
            productRepository.findByIdForUpdate(productId).orElseThrow(() -> new ApiException("Product not found"));
            StockItem stockItem = stockItemRepository.findByProductIdAndStoreIdForUpdate(productId, request.getStoreId())
                    .orElseThrow(() -> new ApiException("Stock item not found for counted product"));
            BigDecimal applied = snapshot.getVarianceQuantity() != null ? snapshot.getVarianceQuantity()
                    : snapshot.getCountedQuantity().subtract(snapshot.getExpectedAtCount());
            BigDecimal before = stockItem.getQuantity();
            BigDecimal after = before.add(applied);
            if (after.compareTo(BigDecimal.ZERO) < 0) {
                throw new ApiException("Posting the count for " + snapshot.getProduct().getNameEn() + " would take stock to "
                        + after.stripTrailingZeros().toPlainString() + " (current " + before.stripTrailingZeros().toPlainString()
                        + ", correction " + applied.stripTrailingZeros().toPlainString()
                        + "); stock has changed a lot since it was counted - count it again");
            }
            stockItem.setQuantity(after);
            stockItemRepository.save(stockItem);
            if (stockBatchService != null) {
                stockBatchService.adjustIfTracked(store, snapshot.getProduct(), applied, "INVENTORY_COUNT");
            }

            StockMovement movement = new StockMovement();
            movement.setProduct(snapshot.getProduct());
            movement.setStore(store);
            movement.setMovementType("COUNT");
            movement.setQuantity(applied);
            movement.setReason(snapshot.getNotes() == null || snapshot.getNotes().isBlank() ? "Inventory count"
                    : snapshot.getNotes());
            movement.setCreatedBy(SecurityUtil.currentUsername());
            movement.setInventorySnapshot(snapshot);
            stockMovementRepository.save(movement);

            // variance_quantity (the physical-count variance) is left exactly as it was frozen at count entry.
            snapshot.setAppliedVariance(applied);
            snapshot.setCountStatus("POSTED");
            snapshot.setPostedAt(Instant.now());
            snapshot.setPostedBy(actor);
            inventorySnapshotRepository.save(snapshot);

            if (actor != null) {
                java.util.Map<String, Object> beforeLog = new java.util.LinkedHashMap<>();
                beforeLog.put("stockBefore", before);
                java.util.Map<String, Object> afterLog = new java.util.LinkedHashMap<>();
                afterLog.put("snapshotId", snapshot.getId());
                afterLog.put("productId", productId);
                afterLog.put("storeId", request.getStoreId());
                afterLog.put("appliedVariance", applied);
                afterLog.put("stockAfter", after);
                afterLog.put("expectedAtCount", snapshot.getExpectedAtCount());
                afterLog.put("countedQuantity", snapshot.getCountedQuantity());
                afterLog.put("postedBy", actor.getEmail());
                auditService.log(actor, "INVENTORY_COUNT_POST", "InventorySnapshot", String.valueOf(snapshot.getId()), beforeLog, afterLog);
            }

            itemsPosted++;
            if (applied.compareTo(BigDecimal.ZERO) != 0) {
                variancesApplied++;
            }
        }
        InventoryDtos.InventoryCountPostResponse result = new InventoryDtos.InventoryCountPostResponse();
        result.setItemsPosted(itemsPosted);
        result.setVariancesApplied(variancesApplied);
        result.setSnapshotDate(request.getSnapshotDate().toString());
        result.setStoreId(request.getStoreId());
        return result;
    }

    private List<StockItem> resolveStockItems(Long storeId) {
        return storeId == null ? stockItemRepository.findAll() : stockItemRepository.findAllByStoreId(storeId);
    }

    /** Inventory-changing requests must name their store; there is no first-store / default-store fallback. */
    private Store resolveStore(Long storeId) {
        if (storeId == null) {
            throw new ApiException("Store is required");
        }
        return storeRepository.findById(storeId)
                .orElseThrow(() -> new ApiException("Store not found"));
    }

    private String normalizeMovementType(String movementType) {
        if (movementType == null) {
            return "";
        }
        // Normalise legacy aliases written by older code paths
        return switch (movementType) {
            case "IN"              -> "STOCK_IN";
            case "ADJUST"         -> "ADJUSTMENT";
            case "PURCHASE"       -> "STOCK_IN";       // legacy PurchaseService.receive()
            // The following are already canonical — listed here for documentation only
            case "STOCK_IN"       -> "STOCK_IN";
            case "ADJUSTMENT"     -> "ADJUSTMENT";
            case "SALE"           -> "SALE";
            case "RETURN"         -> "RETURN";
            case "GRN"            -> "GRN";
            case "PURCHASE_RETURN"-> "PURCHASE_RETURN";
            case "TRANSFER_IN"    -> "TRANSFER_IN";
            case "TRANSFER_OUT"   -> "TRANSFER_OUT";
            case "PRODUCTION_IN"  -> "PRODUCTION_IN";
            case "PRODUCTION_OUT" -> "PRODUCTION_OUT";
            case "PRODUCTION_CANCEL" -> "PRODUCTION_CANCEL";
            case "WASTE"          -> "WASTE";
            case "COUNT"          -> "COUNT";
            default               -> movementType;
        };
    }
}
