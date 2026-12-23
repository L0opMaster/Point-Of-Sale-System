package com.kaknnea.pos.service;

import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.ProductionOrder;
import com.kaknnea.pos.domain.ProductionOrderLine;
import com.kaknnea.pos.domain.ProductionRecipe;
import com.kaknnea.pos.domain.ProductionRecipeLine;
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
import com.kaknnea.pos.util.SecurityUtil;
import java.math.BigDecimal;
import java.math.RoundingMode;
import java.time.Instant;
import java.time.Year;
import java.util.ArrayList;
import java.util.List;
import java.util.Set;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

@Service
public class ProductionService {
    private final ProductionRecipeRepository recipeRepository;
    private final ProductionOrderRepository orderRepository;
    private final ProductRepository productRepository;
    private final StockItemRepository stockItemRepository;
    private final StockMovementRepository stockMovementRepository;
    private final StoreAccessService storeAccess;

    public ProductionService(
            ProductionRecipeRepository recipeRepository,
            ProductionOrderRepository orderRepository,
            ProductRepository productRepository,
            StockItemRepository stockItemRepository,
            StockMovementRepository stockMovementRepository,
            StoreAccessService storeAccess) {
        this.recipeRepository = recipeRepository;
        this.orderRepository = orderRepository;
        this.productRepository = productRepository;
        this.stockItemRepository = stockItemRepository;
        this.stockMovementRepository = stockMovementRepository;
        this.storeAccess = storeAccess;
    }

    // -------------------------------------------------------------------------
    // Recipes
    // -------------------------------------------------------------------------

    @Transactional(readOnly = true)
    public List<ProductionDtos.RecipeResponse> listRecipes() {
        return recipeRepository.findAll().stream().map(this::toRecipeResponse).toList();
    }

    @Transactional
    public ProductionDtos.RecipeResponse createRecipe(ProductionDtos.RecipeRequest request) {
        ProductionRecipe recipe = new ProductionRecipe();
        applyRecipeCreate(recipe, request);
        return toRecipeResponse(recipeRepository.save(recipe));
    }

    @Transactional
    public ProductionDtos.RecipeResponse updateRecipe(Long id, ProductionDtos.RecipeUpdateRequest request) {
        ProductionRecipe recipe = recipeRepository.findById(id)
                .orElseThrow(() -> new ApiException("Production recipe not found"));
        requireValidRecipeQuantities(request.getOutputQuantity(), request.getLines());
        requireRecipeUnitRules(recipe.getOutputProduct(), request.getOutputQuantity(), null, null);
        recipe.setName(request.getName().trim());
        recipe.setOutputQuantity(request.getOutputQuantity());
        recipe.setActive(request.isActive());
        recipe.setNotes(request.getNotes());
        recipe.getLines().clear();
        recipeRepository.save(recipe); // flush clear before rebuilding lines
        for (ProductionDtos.RecipeLineRequest lineRequest : request.getLines()) {
            Product component = productRepository.findById(lineRequest.getComponentProductId())
                    .orElseThrow(() -> new ApiException("Component product not found"));
            if (!component.isTrackInventory()) {
                throw new ApiException(component.getNameEn() + " must track inventory");
            }
            requireRecipeUnitRules(null, null, component, lineRequest.getComponentQuantity());
            ProductionRecipeLine line = new ProductionRecipeLine();
            line.setRecipe(recipe);
            line.setComponentProduct(component);
            line.setComponentQuantity(lineRequest.getComponentQuantity());
            recipe.getLines().add(line);
        }
        return toRecipeResponse(recipeRepository.save(recipe));
    }

    @Transactional
    public void deactivateRecipe(Long id) {
        ProductionRecipe recipe = recipeRepository.findById(id)
                .orElseThrow(() -> new ApiException("Production recipe not found"));
        recipe.setActive(false);
        recipeRepository.save(recipe);
    }

    // -------------------------------------------------------------------------
    // Availability check
    // -------------------------------------------------------------------------

    @Transactional(readOnly = true)
    public ProductionDtos.AvailabilityCheckResponse checkAvailability(
            ProductionDtos.AvailabilityCheckRequest request) {
        // The stock levels of a store are that store's data: the caller must be authorized for it (400 if missing).
        request.setStoreId(storeAccess.requireStoreAccessOrDefault(request.getStoreId()).getId());
        ProductionRecipe recipe = recipeRepository.findById(request.getRecipeId())
                .orElseThrow(() -> new ApiException("Production recipe not found"));
        BigDecimal baseOutput = recipe.getOutputQuantity();
        if (baseOutput == null || baseOutput.compareTo(BigDecimal.ZERO) <= 0) {
            throw new ApiException("Recipe output quantity must be greater than zero");
        }
        BigDecimal ratio = request.getProducedQuantity().divide(baseOutput, 6, RoundingMode.HALF_UP);

        List<ProductionDtos.AvailabilityCheckResponse.ComponentAvailability> components = new ArrayList<>();
        boolean allSufficient = true;

        for (ProductionRecipeLine recipeLine : recipe.getLines()) {
            BigDecimal required = recipeLine.getComponentQuantity()
                    .multiply(ratio).setScale(4, RoundingMode.HALF_UP);
            BigDecimal onHand = stockItemRepository
                    .findByProductIdAndStoreId(recipeLine.getComponentProduct().getId(), request.getStoreId())
                    .map(StockItem::getQuantity)
                    .orElse(BigDecimal.ZERO);
            boolean sufficient = onHand.compareTo(required) >= 0;
            if (!sufficient)
                allSufficient = false;

            ProductionDtos.AvailabilityCheckResponse.ComponentAvailability ca =
                    new ProductionDtos.AvailabilityCheckResponse.ComponentAvailability();
            ca.setProductId(recipeLine.getComponentProduct().getId());
            ca.setProductNameEn(recipeLine.getComponentProduct().getNameEn());
            ca.setStockUnitCode(recipeLine.getComponentProduct().getStockUnit() != null
                    ? recipeLine.getComponentProduct().getStockUnit().getCode()
                    : null);
            ca.setRequired(required);
            ca.setOnHand(onHand);
            ca.setSufficient(sufficient);
            components.add(ca);
        }

        ProductionDtos.AvailabilityCheckResponse response = new ProductionDtos.AvailabilityCheckResponse();
        response.setAvailable(allSufficient);
        response.setComponents(components);
        return response;
    }

    // -------------------------------------------------------------------------
    // Production orders — 4-stage workflow
    // -------------------------------------------------------------------------

    @Transactional(readOnly = true)
    public List<ProductionDtos.ProductionOrderResponse> listOrders(Long storeId) {
        return listOrders(storeId, false);
    }

    /**
     * {@code allStores}: every store's orders, for a caller with global access only (403 otherwise; naming a store as well is a 400).
     * Otherwise as before: the named store (authorized), else every store the caller may use.
     */
    @Transactional(readOnly = true)
    public List<ProductionDtos.ProductionOrderResponse> listOrders(Long storeId, boolean allStores) {
        if (allStores) {
            if (storeId != null) {
                throw new ApiException("Send either storeId or allStores, not both");
            }
            if (!storeAccess.hasAllStoresAccess()) {
                throw new com.kaknnea.pos.exception.ActionForbiddenException("Only Top Management can view every store at once");
            }
            return orderRepository.findAll(org.springframework.data.domain.Sort.by("id")).stream().map(this::toOrderResponse).toList();
        }
        Set<Long> stores;
        if (storeId != null) {
            // An explicit filter is a request for that store's data: authorize it first.
            storeAccess.requireStoreAccess(storeId);
            stores = Set.of(storeId);
        } else {
            // No filter: every store the caller may use, and nothing else (none at all -> an empty list).
            stores = storeAccess.permittedStoreIds();
        }
        if (stores.isEmpty()) {
            return List.of();
        }
        return orderRepository.findByStoreIdInOrderByIdAsc(stores).stream().map(this::toOrderResponse).toList();
    }

    /** Stage 1: Create a DRAFT order — no stock touched. */
    @Transactional
    public ProductionDtos.ProductionOrderResponse createOrder(ProductionDtos.ProductionOrderRequest request) {
        // Authorize first, before anything else is read: a missing store is a 400, a store the caller may not use is a
        // 403. There is no default store.
        Store store = storeAccess.requireStoreAccessOrDefault(request.getStoreId());
        ProductionRecipe recipe = recipeRepository.findById(request.getRecipeId())
                .orElseThrow(() -> new ApiException("Production recipe not found"));
        BigDecimal baseOutput = recipe.getOutputQuantity();
        if (baseOutput == null || baseOutput.compareTo(BigDecimal.ZERO) <= 0) {
            throw new ApiException("Recipe output quantity must be greater than zero");
        }
        // A zero or negative plan would make the order "consume" a non-positive amount of every ingredient when it is
        // started (a negative amount ADDS stock); the column holds 2 decimals, so a wider value would be rounded.
        if (request.getPlannedQuantity() == null || request.getPlannedQuantity().compareTo(BigDecimal.ZERO) <= 0) {
            throw new ApiException("Planned quantity must be greater than zero");
        }
        QuantityMath.requireStockMovementQuantity(request.getPlannedQuantity(), "Planned quantity",
                ProductUnitRules.stockAllowsFraction(recipe.getOutputProduct()));

        ProductionOrder order = new ProductionOrder();
        order.setRecipe(recipe);
        order.setStore(store);
        order.setStatus("DRAFT");
        order.setPlannedQuantity(request.getPlannedQuantity());
        order.setProducedQuantity(BigDecimal.ZERO);
        order.setWasteQuantity(BigDecimal.ZERO);
        order.setNotes(request.getNotes());
        order.setCreatedBy(SecurityUtil.currentUsername());
        order.setLines(new ArrayList<>());

        BigDecimal ratio = request.getPlannedQuantity().divide(baseOutput, 6, RoundingMode.HALF_UP);
        for (ProductionRecipeLine recipeLine : recipe.getLines()) {
            BigDecimal plannedQty = recipeLine.getComponentQuantity()
                    .multiply(ratio).setScale(2, RoundingMode.HALF_UP);
            ProductionOrderLine line = new ProductionOrderLine();
            line.setProductionOrder(order);
            line.setComponentProduct(recipeLine.getComponentProduct());
            line.setPlannedQuantity(plannedQty);
            line.setConsumedQuantity(BigDecimal.ZERO); // not consumed yet
            order.getLines().add(line);
        }

        ProductionOrder saved = orderRepository.save(order);
        assignOrderNumber(saved);
        return toOrderResponse(saved);
    }

    /** Stage 2: Start the order — DRAFT → IN_PROGRESS, deduct component stock. */
    @Transactional
    public ProductionDtos.ProductionOrderResponse startOrder(Long id) {
        ProductionOrder order = lockAuthorizedOrder(id);
        if (!"DRAFT".equals(order.getStatus())) {
            throw new ApiException("Only DRAFT orders can be started");
        }
        Store store = order.getStore();
        ProductionRecipe recipe = order.getRecipe();
        BigDecimal baseOutput = recipe.getOutputQuantity();
        BigDecimal ratio = order.getPlannedQuantity().divide(baseOutput, 6, RoundingMode.HALF_UP);

        for (ProductionOrderLine line : orderRepository.findLinesForUpdate(order.getId())) {
            Product component = line.getComponentProduct();
            BigDecimal consumedQty = line.getPlannedQuantity(); // use planned as consumed on start
            lockProduct(component);
            StockItem stockItem = stockItemRepository
                    .findByProductIdAndStoreIdForUpdate(component.getId(), store.getId())
                    .orElseGet(() -> {
                        StockItem s = new StockItem();
                        s.setProduct(component);
                        s.setStore(store);
                        s.setQuantity(BigDecimal.ZERO);
                        s.setLowStockThreshold(component.getLowStockThreshold());
                        return stockItemRepository.save(s);
                    });
            if (stockItem.getQuantity().compareTo(consumedQty) < 0) {
                throw new ApiException("Insufficient stock for " + component.getNameEn()
                        + " (need " + consumedQty.stripTrailingZeros().toPlainString()
                        + ", have " + stockItem.getQuantity().stripTrailingZeros().toPlainString() + ")");
            }
            stockItem.setQuantity(stockItem.getQuantity().subtract(consumedQty));
            stockItemRepository.save(stockItem);
            postMovement(store, component, consumedQty.negate(),
                    "PRODUCTION_OUT", "Production start: " + recipe.getName());
            line.setConsumedQuantity(consumedQty);
        }

        order.setStatus("IN_PROGRESS");
        order.setStartedAt(Instant.now());
        order.setPostedAt(Instant.now()); // backward compat
        return toOrderResponse(orderRepository.save(order));
    }

    /** Stage 3: Complete the order — IN_PROGRESS → COMPLETED, add output to stock. */
    @Transactional
    public ProductionDtos.ProductionOrderResponse completeOrder(Long id,
            ProductionDtos.CompleteOrderRequest request) {
        ProductionOrder order = lockAuthorizedOrder(id);
        if (!"IN_PROGRESS".equals(order.getStatus())) {
            throw new ApiException("Only IN_PROGRESS orders can be completed");
        }
        // Same lock order as start and cancel: order row, then its lines (by component product id), then the products.
        // The response reports each line's consumedQuantity, which a start that this call waited behind has just
        // written: read it with the locking query (a current read), not through order.getLines() - a lazy ordinary
        // read here would use this transaction's pre-wait snapshot and could show 0 consumed.
        List<ProductionOrderLine> lines = orderRepository.findLinesForUpdate(order.getId());
        if (request.getProducedQuantity().compareTo(BigDecimal.ZERO) <= 0) {
            throw new ApiException("Produced quantity must be greater than zero");
        }
        QuantityMath.requireStockMovementQuantity(request.getProducedQuantity(), "Produced quantity",
                ProductUnitRules.stockAllowsFraction(order.getRecipe().getOutputProduct()));

        Store store = order.getStore();
        ProductionRecipe recipe = order.getRecipe();
        BigDecimal producedQty = request.getProducedQuantity();
        BigDecimal wasteQty = request.getWasteQuantity() == null ? BigDecimal.ZERO : request.getWasteQuantity();
        if (wasteQty.compareTo(BigDecimal.ZERO) < 0) {
            throw new ApiException("Waste quantity cannot be negative");
        }
        QuantityMath.requireStockMovementQuantity(wasteQty, "Waste quantity",
                ProductUnitRules.stockAllowsFraction(order.getRecipe().getOutputProduct()));
        if (wasteQty.compareTo(producedQty) > 0) {
            throw new ApiException("Waste quantity cannot be more than the produced quantity");
        }

        order.setProducedQuantity(producedQty);
        order.setWasteQuantity(wasteQty);
        if (request.getNotes() != null && !request.getNotes().isBlank()) {
            order.setNotes(request.getNotes());
        }

        // Add produced output to stock
        Product outputProduct = recipe.getOutputProduct();
        lockProduct(outputProduct);
        BigDecimal netProducedQty = producedQty.subtract(wasteQty);
        BigDecimal onHandBefore = stockItemRepository.totalOnHandLocked(outputProduct.getId());
        StockItem outputStock = stockItemRepository
                .findByProductIdAndStoreIdForUpdate(outputProduct.getId(), store.getId())
                .orElseGet(() -> {
                    StockItem item = new StockItem();
                    item.setProduct(outputProduct);
                    item.setStore(store);
                    item.setQuantity(BigDecimal.ZERO);
                    item.setLowStockThreshold(outputProduct.getLowStockThreshold());
                    return item;
                });
        // Waste is part of what came off the line but never reaches the shelf,
        // so stock rises by produced - waste — the same net the two movements
        // below add up to (PRODUCTION_IN +produced, WASTE -waste).
        outputStock.setQuantity(outputStock.getQuantity().add(netProducedQty));
        outputStock.setLowStockThreshold(outputProduct.getLowStockThreshold());
        stockItemRepository.save(outputStock);
        BigDecimal outputBatchUnitCost = computeProductionUnitCost(lines, netProducedQty);
        if (outputBatchUnitCost != null) {
            outputProduct.setCost(WeightedAverageCost.fold(
                    outputProduct.getCost(), onHandBefore, netProducedQty, outputBatchUnitCost));
            productRepository.save(outputProduct);
        }
        postMovement(store, outputProduct, producedQty,
                "PRODUCTION_IN", "Production output: " + recipe.getName());

        if (wasteQty.compareTo(BigDecimal.ZERO) > 0) {
            postMovement(store, outputProduct, wasteQty.negate(),
                    "WASTE", "Production waste: " + recipe.getName());
        }

        order.setStatus("COMPLETED");
        order.setCompletedAt(Instant.now());
        // Listed by line id, as order.getLines() is, though they were locked by component product id.
        return toOrderResponse(orderRepository.save(order),
                lines.stream().sorted(java.util.Comparator.comparing(ProductionOrderLine::getId)).toList());
    }

    /** Stage 4: Cancel the order — DRAFT or IN_PROGRESS → CANCELLED, reverse stock if needed. */
    @Transactional
    public ProductionDtos.ProductionOrderResponse cancelOrder(Long id,
            ProductionDtos.CancelOrderRequest request) {
        ProductionOrder order = lockAuthorizedOrder(id);
        if (!"DRAFT".equals(order.getStatus()) && !"IN_PROGRESS".equals(order.getStatus())) {
            throw new ApiException("Only DRAFT or IN_PROGRESS orders can be cancelled");
        }

        Store store = order.getStore();
        ProductionRecipe recipe = order.getRecipe();

        if ("IN_PROGRESS".equals(order.getStatus())) {
            // Reverse component deductions
            for (ProductionOrderLine line : orderRepository.findLinesForUpdate(order.getId())) {
                BigDecimal consumed = line.getConsumedQuantity();
                if (consumed == null || consumed.compareTo(BigDecimal.ZERO) <= 0) continue;
                lockProduct(line.getComponentProduct());
                StockItem stockItem = stockItemRepository
                        .findByProductIdAndStoreIdForUpdate(line.getComponentProduct().getId(), store.getId())
                        .orElseGet(() -> {
                            StockItem item = new StockItem();
                            item.setProduct(line.getComponentProduct());
                            item.setStore(store);
                            item.setQuantity(BigDecimal.ZERO);
                            item.setLowStockThreshold(line.getComponentProduct().getLowStockThreshold());
                            return item;
                        });
                stockItem.setQuantity(stockItem.getQuantity().add(consumed));
                stockItemRepository.save(stockItem);
                postMovement(store, line.getComponentProduct(), consumed,
                        "PRODUCTION_CANCEL", "Production cancelled: " + recipe.getName());
            }
        }

        order.setStatus("CANCELLED");
        order.setCancelledAt(Instant.now());
        order.setCancelReason(request != null && request.getReason() != null ? request.getReason().trim() : null);
        return toOrderResponse(orderRepository.save(order));
    }

    // -------------------------------------------------------------------------
    // Private helpers
    // -------------------------------------------------------------------------

    private void assignOrderNumber(ProductionOrder order) {
        if (order.getOrderNumber() == null) {
            order.setOrderNumber(
                    String.format("MO-%d-%04d", Year.now().getValue(), order.getId()));
            orderRepository.save(order);
        }
    }

    /**
     * A recipe's output and component quantities are positive and storable exactly in their {@code DECIMAL(18,2)} columns.
     * A non-positive component quantity would make a started order consume zero or a negative amount of that ingredient.
     */
    private void requireValidRecipeQuantities(BigDecimal outputQuantity,
            List<ProductionDtos.RecipeLineRequest> lines) {
        if (outputQuantity == null || outputQuantity.compareTo(BigDecimal.ZERO) <= 0) {
            throw new ApiException("Recipe output quantity must be greater than zero");
        }
        QuantityMath.requireDocumentQuantity(outputQuantity, "Recipe output quantity");
        for (ProductionDtos.RecipeLineRequest lineRequest : lines) {
            BigDecimal qty = lineRequest.getComponentQuantity();
            if (qty == null || qty.compareTo(BigDecimal.ZERO) <= 0) {
                throw new ApiException("Component quantity must be greater than zero");
            }
            QuantityMath.requireDocumentQuantity(qty, "Component quantity");
        }
    }

    /** The unit rule of the recipe's products: the output quantity follows the output product, each line its component. */
    private void requireRecipeUnitRules(Product outputProduct, BigDecimal outputQuantity, Product component, BigDecimal componentQuantity) {
        if (outputProduct != null && outputQuantity != null) {
            QuantityMath.requireUnitQuantity(outputQuantity, "Recipe output quantity", ProductUnitRules.stockAllowsFraction(outputProduct));
        }
        if (component != null && componentQuantity != null) {
            QuantityMath.requireUnitQuantity(componentQuantity, "Component quantity", ProductUnitRules.stockAllowsFraction(component));
        }
    }

    private void applyRecipeCreate(ProductionRecipe recipe, ProductionDtos.RecipeRequest request) {
        requireValidRecipeQuantities(request.getOutputQuantity(), request.getLines());
        Product outputProduct = productRepository.findById(request.getOutputProductId())
                .orElseThrow(() -> new ApiException("Output product not found"));
        if (!outputProduct.isTrackInventory()) {
            throw new ApiException("Output product must track inventory");
        }
        requireRecipeUnitRules(outputProduct, request.getOutputQuantity(), null, null);
        recipe.setName(request.getName().trim());
        recipe.setOutputProduct(outputProduct);
        recipe.setOutputQuantity(request.getOutputQuantity());
        recipe.setActive(request.isActive());
        recipe.setNotes(request.getNotes());
        if (recipe.getLines() == null)
            recipe.setLines(new ArrayList<>());
        recipe.getLines().clear();
        for (ProductionDtos.RecipeLineRequest lineRequest : request.getLines()) {
            Product component = productRepository.findById(lineRequest.getComponentProductId())
                    .orElseThrow(() -> new ApiException("Component product not found"));
            if (!component.isTrackInventory()) {
                throw new ApiException(component.getNameEn() + " must track inventory");
            }
            requireRecipeUnitRules(null, null, component, lineRequest.getComponentQuantity());
            ProductionRecipeLine line = new ProductionRecipeLine();
            line.setRecipe(recipe);
            line.setComponentProduct(component);
            line.setComponentQuantity(lineRequest.getComponentQuantity());
            recipe.getLines().add(line);
        }
    }

    /**
     * Authorize, then lock, then (the caller) re-validate: the order's store is read as a scalar so the order itself is
     * NOT loaded - and cached in the persistence context - before the lock; the locking read below therefore returns
     * a fresh row, and the status the caller checks is the status under the lock. A second concurrent start / complete
     * / cancel waits here and then sees the first one's result. An unknown id is still the existing 400.
     *
     * <p>Caveat for anyone extending this: the scalar read and the authorization above are ordinary reads and so
     * fix this transaction's REPEATABLE READ snapshot BEFORE the lock wait. Whatever mutable data is read after the
     * lock must be read with a locking query (as {@code findLinesForUpdate} and the stock / product lock queries
     * do); an ordinary read, or a lazy collection, can return pre-wait values.
     */
    private ProductionOrder lockAuthorizedOrder(Long id) {
        Long storeId = orderRepository.findStoreIdById(id)
                .orElseThrow(() -> new ApiException("Production order not found"));
        storeAccess.requireStoreAccess(storeId);
        return orderRepository.findByIdForUpdate(id)
                .orElseThrow(() -> new ApiException("Production order not found"));
    }

    /** Product row lock first, then its stock row - the same order the sale and inventory services use. */
    private void lockProduct(Product product) {
        productRepository.findByIdForUpdate(product.getId())
                .orElseThrow(() -> new ApiException("Product not found"));
    }

    private void postMovement(Store store, Product product, BigDecimal quantity,
            String type, String reason) {
        StockMovement movement = new StockMovement();
        movement.setStore(store);
        movement.setProduct(product);
        movement.setQuantity(quantity);
        movement.setMovementType(type);
        movement.setReason(reason);
        movement.setCreatedBy(SecurityUtil.currentUsername());
        stockMovementRepository.save(movement);
    }

    // -------------------------------------------------------------------------
    // Mappers
    // -------------------------------------------------------------------------

    private ProductionDtos.RecipeResponse toRecipeResponse(ProductionRecipe recipe) {
        ProductionDtos.RecipeResponse response = new ProductionDtos.RecipeResponse();
        response.setId(recipe.getId());
        response.setName(recipe.getName());
        response.setOutputProductId(recipe.getOutputProduct().getId());
        response.setOutputProductNameEn(recipe.getOutputProduct().getNameEn());
        response.setOutputQuantity(recipe.getOutputQuantity());
        response.setActive(recipe.isActive());
        response.setNotes(recipe.getNotes());
        response.setLines(recipe.getLines().stream().map(line -> {
            ProductionDtos.RecipeLineResponse lr = new ProductionDtos.RecipeLineResponse();
            lr.setId(line.getId());
            lr.setComponentProductId(line.getComponentProduct().getId());
            lr.setComponentProductNameEn(line.getComponentProduct().getNameEn());
            lr.setComponentQuantity(line.getComponentQuantity());
            lr.setComponentStockUnitCode(line.getComponentProduct().getStockUnit() != null
                    ? line.getComponentProduct().getStockUnit().getCode()
                    : null);
            return lr;
        }).toList());
        return response;
    }

    private ProductionDtos.ProductionOrderResponse toOrderResponse(ProductionOrder order) {
        return toOrderResponse(order, order.getLines());
    }

    private ProductionDtos.ProductionOrderResponse toOrderResponse(ProductionOrder order, List<ProductionOrderLine> lines) {
        ProductionDtos.ProductionOrderResponse response = new ProductionDtos.ProductionOrderResponse();
        response.setId(order.getId());
        response.setOrderNumber(order.getOrderNumber());
        response.setRecipeId(order.getRecipe().getId());
        response.setRecipeName(order.getRecipe().getName());
        response.setStoreId(order.getStore().getId());
        response.setStoreName(order.getStore().getName());
        response.setStatus(order.getStatus());
        response.setPlannedQuantity(order.getPlannedQuantity());
        response.setProducedQuantity(order.getProducedQuantity());
        response.setWasteQuantity(order.getWasteQuantity());
        response.setPostedAt(order.getPostedAt() == null ? null : order.getPostedAt().toString());
        response.setStartedAt(order.getStartedAt() == null ? null : order.getStartedAt().toString());
        response.setCompletedAt(order.getCompletedAt() == null ? null : order.getCompletedAt().toString());
        response.setCancelledAt(order.getCancelledAt() == null ? null : order.getCancelledAt().toString());
        response.setCancelReason(order.getCancelReason());
        response.setNotes(order.getNotes());
        response.setCreatedBy(order.getCreatedBy());
        BigDecimal planned = order.getPlannedQuantity();
        BigDecimal produced = order.getProducedQuantity();
        if (planned != null && planned.compareTo(BigDecimal.ZERO) > 0
                && produced != null && produced.compareTo(BigDecimal.ZERO) > 0) {
            response.setYieldPercent(produced
                    .divide(planned, 4, RoundingMode.HALF_UP)
                    .multiply(new BigDecimal("100"))
                    .doubleValue());
        }
        response.setLines(lines.stream().map(line -> {
            ProductionDtos.ProductionOrderLineResponse lr = new ProductionDtos.ProductionOrderLineResponse();
            lr.setId(line.getId());
            lr.setComponentProductId(line.getComponentProduct().getId());
            lr.setComponentProductNameEn(line.getComponentProduct().getNameEn());
            lr.setPlannedQuantity(line.getPlannedQuantity());
            lr.setConsumedQuantity(line.getConsumedQuantity());
            return lr;
        }).toList());
        return response;
    }

    /**
     * Calculates per-unit cost of net produced output from consumed ingredient costs.
     * Returns null when there are no consumed ingredient lines or any consumed ingredient
     * lacks a recorded cost, leaving the output product's existing cost untouched.
     */
    private BigDecimal computeProductionUnitCost(List<ProductionOrderLine> lines, BigDecimal netProducedQty) {
        if (lines == null || lines.isEmpty() || netProducedQty == null || netProducedQty.signum() <= 0) {
            return null;
        }
        BigDecimal totalCost = BigDecimal.ZERO;
        boolean anyConsumed = false;
        for (ProductionOrderLine line : lines) {
            BigDecimal consumed = line.getConsumedQuantity();
            if (consumed == null || consumed.signum() <= 0) {
                continue;
            }
            anyConsumed = true;
            BigDecimal compCost = line.getComponentProduct() == null ? null : line.getComponentProduct().getCost();
            if (compCost == null) {
                return null;
            }
            totalCost = totalCost.add(compCost.multiply(consumed));
        }
        if (!anyConsumed) {
            return null;
        }
        return totalCost.divide(netProducedQty, 2, RoundingMode.HALF_UP);
    }
}
