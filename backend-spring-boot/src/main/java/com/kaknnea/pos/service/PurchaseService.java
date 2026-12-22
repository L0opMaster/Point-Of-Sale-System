package com.kaknnea.pos.service;

import com.kaknnea.pos.domain.*;
import com.kaknnea.pos.dto.PurchaseDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.*;
import com.kaknnea.pos.security.StoreAccessService;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.math.BigDecimal;
import java.math.RoundingMode;
import java.util.Comparator;
import java.util.List;
import java.util.stream.Collectors;

@Service
public class PurchaseService {
    private final PurchaseRepository purchaseRepository;
    private final SupplierRepository supplierRepository;
    private final ProductRepository productRepository;
    private final StockItemRepository stockItemRepository;
    private final StockMovementRepository stockMovementRepository;
    private final StoreAccessService storeAccess;
    private final StoreScopeGuard storeScope;

    public PurchaseService(PurchaseRepository purchaseRepository,
                           SupplierRepository supplierRepository,
                           ProductRepository productRepository,
                           StockItemRepository stockItemRepository,
                           StockMovementRepository stockMovementRepository,
                           StoreAccessService storeAccess,
                           StoreScopeGuard storeScope) {
        this.storeScope = storeScope;
        this.purchaseRepository = purchaseRepository;
        this.supplierRepository = supplierRepository;
        this.productRepository = productRepository;
        this.stockItemRepository = stockItemRepository;
        this.stockMovementRepository = stockMovementRepository;
        this.storeAccess = storeAccess;
    }

    @Transactional(readOnly = true)
    public List<PurchaseDtos.PurchaseResponse> list(Long storeFilter) {
        // the caller's stores (AUDIT: everything, with the excess logged); a legacy purchase with no store is kept
        StoreScopeGuard.ListScope scope = storeScope.listScope(storeFilter, "purchase");
        return storeScope.filterRows(scope, purchaseRepository.findAll(), p -> p.getStore() == null ? null : p.getStore().getId())
                .stream().map(this::toResponse).collect(Collectors.toList());
    }

    @Transactional
    public PurchaseDtos.PurchaseResponse create(PurchaseDtos.PurchaseCreateRequest request) {
        // The destination store names where the stock will land when this purchase is received: it is required (400
        // "Store is required" when missing - there is no store-1 fallback) and the caller must be authorized for it.
        // Checked before anything else is read.
        Store destination = storeAccess.requireStoreAccessOrDefault(request.getStoreId());
        Supplier supplier = supplierRepository.findById(request.getSupplierId())
                .orElseThrow(() -> new ApiException("Supplier not found"));
        Purchase purchase = new Purchase();
        purchase.setSupplier(supplier);
        purchase.setStatus("APPROVED");
        purchase.setPaidAmount(BigDecimal.ZERO);
        // Persist the destination store so receive() uses the correct store
        purchase.setStore(destination);

        List<PurchaseLine> lines = request.getLines().stream().map(lineReq -> {
            Product product = productRepository.findById(lineReq.getProductId())
                    .orElseThrow(() -> new ApiException("Product not found"));
            if (!product.isPurchasable()) {
                throw new ApiException(product.getNameEn() + " is not marked as purchasable");
            }
            if (!product.isTrackInventory()) {
                throw new ApiException(product.getNameEn() + " is not inventory tracked");
            }
            // Same rules as every other purchasing line: receiving adds this quantity to stock, so a zero or negative
            // quantity (a hidden stock-out that skips the insufficient-stock check) and a quantity the 2-decimal line
            // column would round are refused, as is a negative unit cost (it would corrupt the weighted-average cost).
            if (lineReq.getQuantity() == null || lineReq.getQuantity().compareTo(BigDecimal.ZERO) <= 0) {
                throw new ApiException("Purchase quantity must be greater than zero");
            }
            QuantityMath.requireStockMovementQuantity(lineReq.getQuantity(), "Purchase quantity",
                    ProductUnitRules.stockAllowsFraction(product));
            if (lineReq.getUnitCost() == null || lineReq.getUnitCost().compareTo(BigDecimal.ZERO) < 0) {
                throw new ApiException("Unit cost cannot be negative");
            }
            PurchaseLine line = new PurchaseLine();
            line.setPurchase(purchase);
            line.setProduct(product);
            line.setQuantity(lineReq.getQuantity());
            line.setUnitCost(lineReq.getUnitCost());
            line.setLineTotal(lineReq.getUnitCost().multiply(lineReq.getQuantity()));
            return line;
        }).collect(Collectors.toList());
        purchase.setLines(lines);

        BigDecimal subtotal = lines.stream().map(PurchaseLine::getLineTotal).reduce(BigDecimal.ZERO, BigDecimal::add);
        BigDecimal tax = subtotal.multiply(BigDecimal.valueOf(request.getTaxRate())).setScale(2, RoundingMode.HALF_UP);
        BigDecimal total = subtotal.add(tax);
        purchase.setSubtotal(subtotal);
        purchase.setTaxAmount(tax);
        purchase.setTotalAmount(total);

        return toResponse(purchaseRepository.save(purchase));
    }

    @Transactional
    public PurchaseDtos.PurchaseResponse receive(Long id) {
        if (!purchaseRepository.existsById(id)) {
            throw new ApiException("Purchase not found");
        }
        // The destination is the store the purchase was created for - there is no store-1 fallback. Read as a scalar
        // so the purchase is NOT loaded (and cached) before the lock below; a purchase with no store (a legacy row)
        // fails here, clearly, before any stock is touched.
        Long storeId = purchaseRepository.findStoreIdById(id).orElseThrow(() -> new ApiException(
                "This purchase has no destination store, so it cannot be received. Set its store first."));
        storeAccess.requireStoreAccess(storeId);
        Purchase purchase = purchaseRepository.findByIdForUpdate(id)
                .orElseThrow(() -> new ApiException("Purchase not found"));
        // Re-read under the lock: a second concurrent receive waits, then sees RECEIVED and stops here.
        boolean alreadyPaid = "PAID".equals(purchase.getStatus());
        if (!List.of("DRAFT", "APPROVED").contains(purchase.getStatus())) {
            throw new ApiException("Purchase already received");
        }
        Store receiveStore = purchase.getStore();

        List<PurchaseLine> lines = new java.util.ArrayList<>(purchase.getLines());
        lines.sort(Comparator.comparing(line -> line.getProduct().getId()));
        for (PurchaseLine line : lines) {
            // Product row first (it also guards the shared weighted-average cost below), then its stock row.
            productRepository.findByIdForUpdate(line.getProduct().getId())
                    .orElseThrow(() -> new ApiException("Product not found"));
            StockItem stock = stockItemRepository.findByProductIdAndStoreIdForUpdate(line.getProduct().getId(), receiveStore.getId())
                    .orElseGet(() -> {
                        StockItem s = new StockItem();
                        s.setProduct(line.getProduct());
                        s.setStore(receiveStore);
                        s.setQuantity(BigDecimal.ZERO);
                        s.setLowStockThreshold(line.getProduct().getLowStockThreshold());
                        return s;
                    });
            BigDecimal oldQty = stock.getQuantity();
            // The cost is weighted by the total on hand in ALL stores, read before this receipt is added.
            BigDecimal onHandBefore = stockItemRepository.totalOnHandLocked(line.getProduct().getId());
            BigDecimal newQty = oldQty.add(line.getQuantity());
            stock.setQuantity(newQty);
            stockItemRepository.save(stock);

            // Weighted-average costing; guard against null cost on new products
            Product product = line.getProduct();
            BigDecimal newCost = WeightedAverageCost.fold(productRepository.findCostForUpdate(product.getId()).orElse(product.getCost()), onHandBefore, line.getQuantity(), line.getUnitCost());
            product.setCost(newCost);
            productRepository.save(product);

            StockMovement movement = new StockMovement();
            movement.setProduct(line.getProduct());
            movement.setStore(receiveStore);
            movement.setMovementType("STOCK_IN");
            movement.setQuantity(line.getQuantity());
            movement.setReason("Purchase #" + purchase.getId());
            stockMovementRepository.save(movement);
        }
        boolean settled = purchase.getPaidAmount() != null && purchase.getTotalAmount() != null
                && purchase.getPaidAmount().compareTo(purchase.getTotalAmount()) >= 0;
        purchase.setStatus(settled ? "PAID" : "RECEIVED");
        return toResponse(purchaseRepository.save(purchase));
    }

    @Transactional
    public PurchaseDtos.PurchaseResponse pay(Long id, PurchaseDtos.PurchasePayRequest request) {
        Purchase purchase = purchaseRepository.findById(id).orElseThrow(() -> new ApiException("Purchase not found"));
        if (purchase.getStore() != null) {
            storeAccess.requireStoreAccess(purchase.getStore().getId());
        }
        purchase.setPaidAmount(purchase.getPaidAmount().add(request.getAmount()));
        if ("RECEIVED".equals(purchase.getStatus())
                && purchase.getPaidAmount().compareTo(purchase.getTotalAmount()) >= 0) {
            purchase.setStatus("PAID");
        }
        return toResponse(purchaseRepository.save(purchase));
    }

    private PurchaseDtos.PurchaseResponse toResponse(Purchase purchase) {
        PurchaseDtos.PurchaseResponse resp = new PurchaseDtos.PurchaseResponse();
        resp.setId(purchase.getId());
        resp.setSupplierId(purchase.getSupplier().getId());
        resp.setStatus(purchase.getStatus());
        resp.setSubtotal(purchase.getSubtotal());
        resp.setTaxAmount(purchase.getTaxAmount());
        resp.setTotalAmount(purchase.getTotalAmount());
        resp.setPaidAmount(purchase.getPaidAmount());
        resp.setLines(purchase.getLines().stream().map(line -> {
            PurchaseDtos.PurchaseLineResponse lr = new PurchaseDtos.PurchaseLineResponse();
            lr.setProductId(line.getProduct().getId());
            lr.setProductNameEn(line.getProduct().getNameEn());
            lr.setProductNameKm(line.getProduct().getNameKm());
            lr.setPurchaseUnitCode(line.getProduct().getPurchaseUnit() != null ? line.getProduct().getPurchaseUnit().getCode() : "EACH");
            lr.setQuantity(line.getQuantity());
            lr.setUnitCost(line.getUnitCost());
            lr.setLineTotal(line.getLineTotal());
            return lr;
        }).collect(Collectors.toList()));
        return resp;
    }
}
