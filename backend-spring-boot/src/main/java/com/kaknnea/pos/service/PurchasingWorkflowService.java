package com.kaknnea.pos.service;

import com.kaknnea.pos.domain.*;
import com.kaknnea.pos.util.BusinessTime;
import com.kaknnea.pos.dto.PurchasingWorkflowDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.*;
import com.kaknnea.pos.security.StoreAccessService;
import com.kaknnea.pos.util.DocumentNumberUtil;
import jakarta.persistence.EntityNotFoundException;
import jakarta.persistence.criteria.JoinType;
import jakarta.persistence.criteria.Predicate;
import org.hibernate.ObjectNotFoundException;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.PageRequest;
import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.domain.Specification;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.math.BigDecimal;
import java.math.RoundingMode;
import java.time.Instant;
import java.time.LocalDate;
import java.time.Year;
import java.time.ZoneId;
import java.util.ArrayList;
import java.util.List;

@Service
public class PurchasingWorkflowService {
    private static final ZoneId REPORT_ZONE = ZoneId.of("Asia/Phnom_Penh");
    /** The column sizes of supplier_invoices.invoice_number and .notes. */
    private static final int MAX_INVOICE_NUMBER_LENGTH = 120;
    private static final int MAX_INVOICE_NOTES_LENGTH = 255;
    /** The unique index of V158: one invoice number per supplier. */
    static final String INVOICE_NUMBER_UNIQUE_INDEX = "uk_supplier_invoices_supplier_number";
    /** What the client is told when a number is taken - found by the application check or by the unique index. */
    public static final String INVOICE_NUMBER_TAKEN = "This supplier already has a bill with this invoice number";

    /**
     * True only if {@code failure} (or something it was caused by) is the database refusing a second bill with the same
     * number for a supplier - the unique index of V158 - and nothing else: any other constraint, any other database
     * error and any other exception answer false. Called AFTER the transaction has ended (rolled back), by the web layer.
     */
    public static boolean isInvoiceNumberConflict(Throwable failure) {
        Throwable cause = failure;
        for (int depth = 0; cause != null && depth < 12; depth++, cause = cause.getCause()) {
            String message = cause.getMessage();
            if (cause instanceof java.sql.SQLException && message != null && message.contains("Duplicate entry")
                    && message.contains(INVOICE_NUMBER_UNIQUE_INDEX)) {
                return true;
            }
        }
        return false;
    }

    /** The CHECK constraint of V159: an invoice number is not empty and has no leading or trailing character 0-32. */
    static final String INVOICE_NUMBER_CANONICAL_CHECK = "chk_supplier_invoices_number_canonical";
    /** MySQL's vendor error code for a violated CHECK constraint (ER_CHECK_CONSTRAINT_VIOLATED). */
    private static final int MYSQL_CHECK_CONSTRAINT_VIOLATED = 3819;
    /**
     * The constraint name as a whole identifier: not preceded or followed by another identifier character, so a longer
     * name that merely starts or ends with it (chk_supplier_invoices_number_canonical_v2) does not match. It does not
     * depend on how the server quotes the name in its message ('name' on MySQL 8.0/8.4/9.x as observed).
     */
    private static final java.util.regex.Pattern INVOICE_NUMBER_CANONICAL_CHECK_NAME = java.util.regex.Pattern.compile(
            "(?<![A-Za-z0-9_$])" + java.util.regex.Pattern.quote(INVOICE_NUMBER_CANONICAL_CHECK) + "(?![A-Za-z0-9_$])");
    /** What the client is told when the database refuses a number that is empty or starts/ends with whitespace. */
    public static final String INVOICE_NUMBER_NOT_CANONICAL = "Invoice number cannot be empty or start or end with whitespace.";

    /**
     * True only if {@code failure} (or something it was caused by) is MySQL refusing a row because of the V159 CHECK
     * constraint on the invoice number: a {@link java.sql.SQLException} whose vendor error code is exactly 3819 AND whose
     * message names {@value #INVOICE_NUMBER_CANONICAL_CHECK} as a whole identifier (a longer name that merely begins or
     * ends with it does not count). Any other error code, any other constraint, any other
     * database error and any other exception answer false. Called AFTER the transaction has ended (rolled back), by the
     * web layer. The application trims every number it stores, so this only fires for a path that bypassed that.
     */
    public static boolean isInvoiceNumberFormatViolation(Throwable failure) {
        Throwable cause = failure;
        for (int depth = 0; cause != null && depth < 12; depth++, cause = cause.getCause()) {
            String message = cause.getMessage();
            if (cause instanceof java.sql.SQLException sqlFailure
                    && sqlFailure.getErrorCode() == MYSQL_CHECK_CONSTRAINT_VIOLATED
                    && message != null && INVOICE_NUMBER_CANONICAL_CHECK_NAME.matcher(message).find()) {
                return true;
            }
        }
        return false;
    }

    private final SupplierRepository supplierRepository;
    private final ProductRepository productRepository;
    private final PurchaseRfqRepository purchaseRfqRepository;
    private final UserRepository userRepository;
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private StockBatchService stockBatchService;
    private final StoreRepository storeRepository;
    private final PurchaseOrderRepository purchaseOrderRepository;
    private final PurchaseOrderLineRepository purchaseOrderLineRepository;
    private final StoreAccessService storeAccess;
    private final StoreScopeGuard storeScope;
    private final GoodsReceiptRepository goodsReceiptRepository;
    private final SupplierInvoiceRepository supplierInvoiceRepository;
    private final SupplierPaymentRepository supplierPaymentRepository;
    private final PurchaseReturnRepository purchaseReturnRepository;
    private final StockItemRepository stockItemRepository;
    private final StockMovementRepository stockMovementRepository;
    private final PurchaseActivityService purchaseActivityService;
    private final PurchaseAttachmentService purchaseAttachmentService;
    private final EmailService emailService;

    public PurchasingWorkflowService(
            SupplierRepository supplierRepository,
            ProductRepository productRepository,
            PurchaseRfqRepository purchaseRfqRepository,
            UserRepository userRepository,
            StoreRepository storeRepository,
            PurchaseOrderRepository purchaseOrderRepository,
            PurchaseOrderLineRepository purchaseOrderLineRepository,
            StoreAccessService storeAccess,
            StoreScopeGuard storeScope,
            GoodsReceiptRepository goodsReceiptRepository,
            SupplierInvoiceRepository supplierInvoiceRepository,
            SupplierPaymentRepository supplierPaymentRepository,
            PurchaseReturnRepository purchaseReturnRepository,
            StockItemRepository stockItemRepository,
            StockMovementRepository stockMovementRepository,
            PurchaseActivityService purchaseActivityService,
            PurchaseAttachmentService purchaseAttachmentService,
            EmailService emailService) {
        this.supplierRepository = supplierRepository;
        this.productRepository = productRepository;
        this.purchaseRfqRepository = purchaseRfqRepository;
        this.userRepository = userRepository;
        this.storeRepository = storeRepository;
        this.purchaseOrderRepository = purchaseOrderRepository;
        this.purchaseOrderLineRepository = purchaseOrderLineRepository;
        this.storeAccess = storeAccess;
        this.storeScope = storeScope;
        this.goodsReceiptRepository = goodsReceiptRepository;
        this.supplierInvoiceRepository = supplierInvoiceRepository;
        this.supplierPaymentRepository = supplierPaymentRepository;
        this.purchaseReturnRepository = purchaseReturnRepository;
        this.stockItemRepository = stockItemRepository;
        this.stockMovementRepository = stockMovementRepository;
        this.purchaseActivityService = purchaseActivityService;
        this.purchaseAttachmentService = purchaseAttachmentService;
        this.emailService = emailService;
    }

    // (store-scope violations are logged in their own transaction, so these can stay read-only)
    @Transactional(readOnly = true)
    public List<PurchasingWorkflowDtos.PurchaseOrderResponse> listPurchaseOrders(Long storeFilter) {
        StoreScopeGuard.ListScope scope = storeScope.listScope(storeFilter, "purchase order");
        return storeScope.filterRows(scope, purchaseOrderRepository.findAll(), order -> order.getStore() == null ? null : order.getStore().getId())
                .stream().map(this::toPurchaseOrderResponse).toList();
    }

    @Transactional(readOnly = true)
    public Page<PurchasingWorkflowDtos.PurchaseOrderResponse> listPurchaseOrdersPage(
            String query,
            String status,
            Long supplierId,
            LocalDate from,
            LocalDate to,
            Long storeFilter,
            Pageable pageable) {
        StoreScopeGuard.ListScope scope = storeScope.listScope(storeFilter, "purchase order");
        Specification<PurchaseOrder> base = purchaseOrderSpec(query, status, supplierId, from, to);
        if (scope.restrictTo() != null) {
            base = base.and(storeIn(scope.restrictTo(), !scope.explicitFilter()));
        } else if (scope.permitted() != null) {
            // AUDIT: the page is not narrowed, but the rows of other stores it matches are counted in the log
            storeScope.logExcess(scope, purchaseOrderRepository.count(base.and(Specification.not(storeIn(scope.permitted(), false)))));
        }
        return purchaseOrderRepository.findAll(base, pageable).map(this::toPurchaseOrderResponse);
    }

    /** Orders of the given stores (and, when {@code withNoStore}, orders with no store). */
    private static <T> Specification<T> storeIn(java.util.Set<Long> storeIds, boolean withNoStore) {
        return (root, query, cb) -> {
            Predicate inStores = storeIds.isEmpty() ? cb.disjunction() : root.get("store").get("id").in(storeIds);
            return withNoStore ? cb.or(inStores, cb.isNull(root.get("store"))) : inStores;
        };
    }

    @Transactional(readOnly = true)
    public List<PurchasingWorkflowDtos.PurchaseRfqResponse> listPurchaseRfqs(Long storeFilter) {
        StoreScopeGuard.ListScope scope = storeScope.listScope(storeFilter, "purchase RFQ");
        return storeScope.filterRows(scope, purchaseRfqRepository.findAll(), r -> r.getStore() == null ? null : r.getStore().getId())
                .stream().map(this::toPurchaseRfqResponse).toList();
    }

    @Transactional(readOnly = true)
    public PurchasingWorkflowDtos.PurchaseRfqResponse getPurchaseRfq(Long id) {
        PurchaseRfq rfq = purchaseRfqRepository.findById(id)
                .orElseThrow(() -> new ApiException("Purchase RFQ not found"));
        if (rfq.getStore() != null) {
            storeAccess.requireStoreAccess(rfq.getStore().getId());
        }
        return toPurchaseRfqResponse(rfq);
    }

    @Transactional
    public PurchasingWorkflowDtos.PurchaseRfqResponse createPurchaseRfq(
            PurchasingWorkflowDtos.PurchaseRfqRequest request) {
        PurchaseRfq rfq = new PurchaseRfq();
        applyPurchaseRfq(rfq, request);
        rfq.setStatus("SUBMITTED");
        PurchaseRfq saved = purchaseRfqRepository.save(rfq);
        purchaseActivityService.log("RFQ", saved.getId(), "CREATE", "RFQ created");
        return toPurchaseRfqResponse(saved);
    }

    @Transactional
    public PurchasingWorkflowDtos.PurchaseRfqResponse updatePurchaseRfq(Long id,
            PurchasingWorkflowDtos.PurchaseRfqRequest request) {
        PurchaseRfq rfq = purchaseRfqRepository.findById(id)
                .orElseThrow(() -> new ApiException("Purchase RFQ not found"));
        if (rfq.getStore() != null) {
            storeAccess.requireStoreAccess(rfq.getStore().getId());
        }
        if (!List.of("DRAFT", "SUBMITTED").contains(rfq.getStatus())) {
            throw new ApiException("Only draft or submitted RFQs can be edited");
        }
        applyPurchaseRfq(rfq, request);
        PurchaseRfq saved = purchaseRfqRepository.save(rfq);
        purchaseActivityService.log("RFQ", saved.getId(), "UPDATE", "RFQ updated");
        return toPurchaseRfqResponse(saved);
    }

    @Transactional
    public PurchasingWorkflowDtos.PurchaseRfqResponse transitionPurchaseRfq(Long id, String action) {
        PurchaseRfq rfq = purchaseRfqRepository.findById(id)
                .orElseThrow(() -> new ApiException("Purchase RFQ not found"));
        if (rfq.getStore() != null) {
            storeAccess.requireStoreAccess(rfq.getStore().getId());
        }
        switch (action) {
            case "submit" -> {
                if ("SUBMITTED".equals(rfq.getStatus())) {
                    return toPurchaseRfqResponse(rfq);
                }
                if (!"DRAFT".equals(rfq.getStatus())) {
                    throw new ApiException("Only draft RFQs can be submitted");
                }
                rfq.setStatus("SUBMITTED");
            }
            case "approve" -> {
                if (!"SUBMITTED".equals(rfq.getStatus())) {
                    throw new ApiException("Only submitted RFQs can be approved");
                }
                rfq.setStatus("APPROVED");
                rfq.setApprovedAt(Instant.now());
                rfq.setApprovedByEmail(currentActorEmail());
            }
            case "cancel" -> {
                if ("CANCELLED".equals(rfq.getStatus())) {
                    throw new ApiException("RFQ is already cancelled");
                }
                rfq.setStatus("CANCELLED");
            }
            default -> throw new ApiException("Unsupported RFQ action");
        }
        PurchaseRfq saved = purchaseRfqRepository.save(rfq);
        purchaseActivityService.log("RFQ", saved.getId(), action.toUpperCase(), "RFQ " + action + "ed");
        return toPurchaseRfqResponse(saved);
    }

    @Transactional
    public PurchasingWorkflowDtos.PurchaseOrderResponse convertRfqToPurchaseOrder(Long id) {
        PurchaseRfq rfq = purchaseRfqRepository.findById(id)
                .orElseThrow(() -> new ApiException("Purchase RFQ not found"));
        if (rfq.getStore() != null) {
            storeAccess.requireStoreAccess(rfq.getStore().getId());
        }
        if (!"APPROVED".equals(rfq.getStatus())) {
            throw new ApiException("Only approved RFQs can be converted to a purchase order");
        }
        if (rfq.getSupplier() == null) {
            throw new ApiException("Choose a supplier before converting this RFQ");
        }
        PurchaseOrder order = new PurchaseOrder();
        order.setSupplier(rfq.getSupplier());
        // the RFQ's own store, else the caller's (device -> register -> store, or their single store; 400 otherwise)
        order.setStore(resolveStore(rfq.getStore() != null ? rfq.getStore().getId() : null, "purchase order from RFQ"));
        order.setStatus("SUBMITTED");
        order.setTaxRate(BigDecimal.ZERO);
        order.setSubtotal(rfq.getSubtotal());
        order.setTaxAmount(rfq.getTaxAmount());
        order.setTotalAmount(rfq.getTotalAmount());
        order.setNotes(rfq.getNotes());
        order.setOrderedAt(Instant.now());
        order.setOrderDeadline(rfq.getTargetDate());
        order.setLines(new ArrayList<>());
        for (PurchaseRfqLine rfqLine : rfq.getLines()) {
            PurchaseOrderLine line = new PurchaseOrderLine();
            line.setPurchaseOrder(order);
            line.setProduct(rfqLine.getProduct());
            line.setOrderedQuantity(rfqLine.getRequestedQuantity());
            line.setReceivedQuantity(BigDecimal.ZERO);
            line.setUnitCost(rfqLine.getEstimatedUnitCost() == null ? BigDecimal.ZERO : rfqLine.getEstimatedUnitCost());
            line.setLineTotal(line.getOrderedQuantity().multiply(line.getUnitCost()));
            order.getLines().add(line);
        }
        PurchaseOrder savedOrder = purchaseOrderRepository.save(order);
        assignPoReference(savedOrder);
        rfq.setStatus("CONVERTED");
        purchaseRfqRepository.save(rfq);
        purchaseActivityService.log("RFQ", rfq.getId(), "CONVERT", "RFQ converted to PO #" + savedOrder.getId());
        purchaseActivityService.log("PO", savedOrder.getId(), "CREATE",
                "Purchase order created from RFQ #" + rfq.getId());
        return toPurchaseOrderResponse(savedOrder);
    }

    @Transactional(readOnly = true)
    public PurchasingWorkflowDtos.PurchaseOrderResponse getPurchaseOrder(Long id) {
        PurchaseOrder order = purchaseOrderRepository.findById(id)
                .orElseThrow(() -> new ApiException("Purchase order not found"));
        if (order.getStore() != null) {
            storeAccess.requireStoreAccess(order.getStore().getId());
        }
        return toPurchaseOrderResponse(order);
    }

    @Transactional
    public PurchasingWorkflowDtos.PurchaseOrderResponse createPurchaseOrder(
            PurchasingWorkflowDtos.PurchaseOrderRequest request) {
        PurchaseOrder order = new PurchaseOrder();
        applyPurchaseOrder(order, request);
        order.setStatus("SUBMITTED");
        order.setOrderedAt(Instant.now());
        PurchaseOrder saved = purchaseOrderRepository.save(order);
        assignPoReference(saved);
        purchaseActivityService.log("PO", saved.getId(), "CREATE", "Purchase order created");
        return toPurchaseOrderResponse(saved);
    }

    @Transactional
    public PurchasingWorkflowDtos.PurchaseOrderResponse updatePurchaseOrder(Long id,
            PurchasingWorkflowDtos.PurchaseOrderRequest request) {
        PurchaseOrder order = purchaseOrderRepository.findById(id)
                .orElseThrow(() -> new ApiException("Purchase order not found"));
        if (order.getStore() != null) {
            storeAccess.requireStoreAccess(order.getStore().getId());
        }
        if (!List.of("DRAFT", "SUBMITTED").contains(order.getStatus())) {
            throw new ApiException("Only draft or submitted purchase orders can be edited");
        }
        applyPurchaseOrder(order, request);
        PurchaseOrder saved = purchaseOrderRepository.save(order);
        purchaseActivityService.log("PO", saved.getId(), "UPDATE", "Purchase order updated");
        return toPurchaseOrderResponse(saved);
    }

    @Transactional
    public PurchasingWorkflowDtos.PurchaseOrderResponse transitionPurchaseOrder(Long id, String action) {
        PurchaseOrder order = purchaseOrderRepository.findById(id)
                .orElseThrow(() -> new ApiException("Purchase order not found"));
        if (order.getStore() != null) {
            storeAccess.requireStoreAccess(order.getStore().getId());
        }
        switch (action) {
            case "submit" -> {
                if ("SUBMITTED".equals(order.getStatus())) {
                    return toPurchaseOrderResponse(order);
                }
                if (!"DRAFT".equals(order.getStatus())) {
                    throw new ApiException("Only draft purchase orders can be submitted");
                }
                order.setStatus("SUBMITTED");
            }
            case "approve" -> {
                if (!"SUBMITTED".equals(order.getStatus())) {
                    throw new ApiException("Only submitted purchase orders can be approved");
                }
                order.setStatus("APPROVED");
                order.setApprovedAt(Instant.now());
            }
            case "cancel" -> {
                if (List.of("RECEIVED", "PARTIALLY_RECEIVED", "CLOSED", "CANCELLED").contains(order.getStatus())) {
                    throw new ApiException("This purchase order can no longer be cancelled");
                }
                order.setStatus("CANCELLED");
            }
            case "close" -> {
                if (!List.of("RECEIVED", "PARTIALLY_RECEIVED").contains(order.getStatus())) {
                    throw new ApiException("Only received purchase orders can be closed");
                }
                order.setStatus("CLOSED");
            }
            case "send" -> {
                if (!List.of("SUBMITTED", "APPROVED", "PARTIALLY_RECEIVED", "RECEIVED").contains(order.getStatus())) {
                    throw new ApiException("Only confirmed purchase orders can be sent");
                }
                String supplierEmail = order.getSupplier().getEmail();
                if (supplierEmail == null || supplierEmail.isBlank()) {
                    throw new ApiException("Supplier email is required before sending this purchase order");
                }
                PurchasingWorkflowDtos.PurchaseOrderResponse response = toPurchaseOrderResponse(order);
                emailService.sendPurchaseOrder(supplierEmail, order.getSupplier().getName(), response);
                order.setSentAt(Instant.now());
            }
            default -> throw new ApiException("Unsupported purchase order action");
        }
        PurchaseOrder saved = purchaseOrderRepository.save(order);
        purchaseActivityService.log("PO", saved.getId(), action.toUpperCase(),
                summarizePurchaseOrderAction(action, saved));
        return toPurchaseOrderResponse(saved);
    }

    @Transactional(readOnly = true)
    public List<PurchasingWorkflowDtos.GoodsReceiptResponse> listGoodsReceipts(Long storeFilter) {
        StoreScopeGuard.ListScope scope = storeScope.listScope(storeFilter, "goods receipt");
        return storeScope.filterRows(scope, goodsReceiptRepository.findAll(), r -> r.getStore() == null ? null : r.getStore().getId())
                .stream().map(this::toGoodsReceiptResponse).toList();
    }

    @Transactional(readOnly = true)
    public PurchasingWorkflowDtos.GoodsReceiptResponse getGoodsReceipt(Long id) {
        GoodsReceipt receipt = goodsReceiptRepository.findById(id)
                .orElseThrow(() -> new ApiException("Goods receipt not found"));
        if (receipt.getStore() != null) {
            storeAccess.requireStoreAccess(receipt.getStore().getId());
        }
        return toGoodsReceiptResponse(receipt);
    }

    /**
     * Posts a goods receipt against an approved / partially received purchase order.
     *
     * <p>Lock order (every step is taken before the next, and nothing is written before the last):
     * <ol>
     *   <li>the order's store is read as a scalar and authorized ({@link StoreAccessService#requireStoreAccess}) - the
     *       order itself is NOT loaded yet, so the locking read below returns a fresh row;
     *   <li>the purchase-order row, then its lines (by line id) - serializes every receipt of the same order, so two
     *       receipts cannot both spend the same outstanding quantity; status and quantities are validated on what
     *       these locking reads return;
     *   <li>every product the receipt touches, in ASCENDING product id, each product row followed by its stock row in
     *       the order's store - the order the sale, transfer, production, conversion and legacy purchase writers use;
     *       a missing stock row is created under its product's lock.
     * </ol>
     * The receipt store is the PURCHASE ORDER's store; a request that names a different one is refused. There is no
     * default store. One goods receipt may name a purchase-order line only once.
     */
    @Transactional
    public PurchasingWorkflowDtos.GoodsReceiptResponse createGoodsReceipt(
            PurchasingWorkflowDtos.GoodsReceiptRequest request) {
        Long orderStoreId = purchaseOrderRepository.findStoreIdById(request.getPurchaseOrderId())
                .orElseThrow(() -> new ApiException("Purchase order not found"));
        // Authorize before anything is locked or written: a store the caller may not use is a 403.
        Store store = storeAccess.requireStoreAccess(orderStoreId);
        if (request.getStoreId() != null && !request.getStoreId().equals(orderStoreId)) {
            throw new ApiException("Goods receipt store must be the purchase order's store");
        }
        PurchaseOrder order = purchaseOrderRepository.findByIdForUpdate(request.getPurchaseOrderId())
                .orElseThrow(() -> new ApiException("Purchase order not found"));
        if (!List.of("APPROVED", "PARTIALLY_RECEIVED").contains(order.getStatus())) {
            throw new ApiException("Only approved purchase orders can be received");
        }
        if (request.getLines() == null || request.getLines().isEmpty()) {
            throw new ApiException("Add at least one goods receipt line");
        }
        List<PurchaseOrderLine> orderLines = purchaseOrderLineRepository.findByPurchaseOrderIdForUpdate(order.getId());
        java.util.Map<Long, PurchaseOrderLine> orderLinesById = new java.util.LinkedHashMap<>();
        for (PurchaseOrderLine orderLine : orderLines) {
            orderLinesById.put(orderLine.getId(), orderLine);
        }

        // Validate EVERY requested line against the locked, current quantities before anything is changed.
        List<PurchaseOrderLine> targets = new ArrayList<>();
        java.util.Set<Long> seenOrderLines = new java.util.HashSet<>();
        for (PurchasingWorkflowDtos.PurchaseDocumentLineRequest lineRequest : request.getLines()) {
            if (lineRequest.getQuantity() == null || lineRequest.getQuantity().compareTo(BigDecimal.ZERO) <= 0) {
                throw new ApiException("Received quantity must be greater than zero");
            }
            QuantityMath.requireDocumentQuantity(lineRequest.getQuantity(), "Received quantity");
            if (lineRequest.getUnitCost() == null || lineRequest.getUnitCost().compareTo(BigDecimal.ZERO) < 0) {
                throw new ApiException("Unit cost cannot be negative");
            }
            PurchaseOrderLine orderLine = lineRequest.getPurchaseOrderLineId() == null ? null
                    : orderLinesById.get(lineRequest.getPurchaseOrderLineId());
            if (orderLine == null) {
                throw new ApiException("Purchase order line not found");
            }
            QuantityMath.requireUnitQuantity(lineRequest.getQuantity(), "Received quantity",
                    ProductUnitRules.stockAllowsFraction(orderLine.getProduct()));
            if (!seenOrderLines.add(orderLine.getId())) {
                // Two lines naming the same order line would each be checked against the same outstanding quantity.
                throw new ApiException("A purchase order line can appear only once in a goods receipt");
            }
            BigDecimal openQty = orderLine.getOrderedQuantity().subtract(orderLine.getReceivedQuantity());
            if (lineRequest.getQuantity().compareTo(openQty) > 0) {
                throw new ApiException("Received quantity exceeds open quantity");
            }
            targets.add(orderLine);
        }

        // Product row, then its stock row, in ascending product id - each distinct product once.
        java.util.Map<Long, Product> lockedProducts = new java.util.TreeMap<>();
        java.util.Map<Long, StockItem> lockedStock = new java.util.HashMap<>();
        for (PurchaseOrderLine orderLine : targets) {
            lockedProducts.putIfAbsent(orderLine.getProduct().getId(), orderLine.getProduct());
        }
        for (Long productId : lockedProducts.keySet()) {
            Product product = productRepository.findByIdForUpdate(productId)
                    .orElseThrow(() -> new ApiException("Product not found"));
            lockedProducts.put(productId, product);
            StockItem stockItem = stockItemRepository.findByProductIdAndStoreIdForUpdate(productId, store.getId())
                    .orElseGet(() -> newStockItem(store, product));
            lockedStock.put(productId, stockItem);
        }

        GoodsReceipt receipt = new GoodsReceipt();
        receipt.setPurchaseOrder(order);
        receipt.setSupplier(order.getSupplier());
        receipt.setStore(store);
        receipt.setStatus("POSTED");
        receipt.setNotes(request.getNotes());
        receipt.setReceivedAt(Instant.now());
        receipt.setLines(new ArrayList<>());
        BigDecimal total = BigDecimal.ZERO;
        for (int i = 0; i < request.getLines().size(); i++) {
            PurchasingWorkflowDtos.PurchaseDocumentLineRequest lineRequest = request.getLines().get(i);
            PurchaseOrderLine orderLine = targets.get(i);
            GoodsReceiptLine receiptLine = new GoodsReceiptLine();
            receiptLine.setGoodsReceipt(receipt);
            receiptLine.setPurchaseOrderLine(orderLine);
            receiptLine.setProduct(orderLine.getProduct());
            receiptLine.setReceivedQuantity(lineRequest.getQuantity());
            receiptLine.setUnitCost(lineRequest.getUnitCost());
            receiptLine.setLineTotal(lineRequest.getUnitCost().multiply(lineRequest.getQuantity()));
            receipt.getLines().add(receiptLine);
            total = total.add(receiptLine.getLineTotal());
        }
        receipt.setTotalAmount(total);
        GoodsReceipt saved = goodsReceiptRepository.save(receipt);
        assignGrnReference(saved);
        for (GoodsReceiptLine receiptLine : saved.getLines()) {
            PurchaseOrderLine orderLine = receiptLine.getPurchaseOrderLine();
            orderLine.setReceivedQuantity(orderLine.getReceivedQuantity().add(receiptLine.getReceivedQuantity()));
            Long productId = orderLine.getProduct().getId();
            applyReceiptToStock(lockedStock.get(productId), store, lockedProducts.get(productId),
                    receiptLine.getReceivedQuantity(), receiptLine.getUnitCost(), "GRN #" + saved.getId());
        }
        updatePurchaseOrderReceiptStatus(order, orderLines);
        purchaseOrderRepository.save(order);
        purchaseActivityService.log("GRN", saved.getId(), "POST", "Goods receipt posted for PO #" + order.getId());
        purchaseActivityService.log("PO", order.getId(), "RECEIVE", "Goods receipt posted: GRN #" + saved.getId());
        return toGoodsReceiptResponse(saved);
    }

    @Transactional(readOnly = true)
    public List<PurchasingWorkflowDtos.SupplierInvoiceResponse> listSupplierInvoices(Long storeFilter) {
        StoreScopeGuard.ListScope scope = storeScope.listScope(storeFilter, "supplier invoice");
        return storeScope.filterRows(scope, supplierInvoiceRepository.findAll(), i -> i.getStore() == null ? null : i.getStore().getId())
                .stream().map(this::toSupplierInvoiceResponse).toList();
    }

    @Transactional(readOnly = true)
    public Page<PurchasingWorkflowDtos.SupplierInvoiceResponse> listSupplierInvoicesPage(
            String query,
            String status,
            Long supplierId,
            LocalDate from,
            LocalDate to,
            Long storeFilter,
            Pageable pageable) {
        StoreScopeGuard.ListScope scope = storeScope.listScope(storeFilter, "supplier invoice");
        Specification<SupplierInvoice> base = supplierInvoiceSpec(query, status, supplierId, from, to);
        if (scope.restrictTo() != null) {
            base = base.and(storeIn(scope.restrictTo(), !scope.explicitFilter()));
        } else if (scope.permitted() != null) {
            storeScope.logExcess(scope, supplierInvoiceRepository.count(base.and(Specification.not(storeIn(scope.permitted(), false)))));
        }
        return supplierInvoiceRepository.findAll(base, pageable).map(this::toSupplierInvoiceResponse);
    }

    @Transactional(readOnly = true)
    public PurchasingWorkflowDtos.SupplierInvoiceResponse getSupplierInvoice(Long id) {
        SupplierInvoice invoice = supplierInvoiceRepository.findById(id)
                .orElseThrow(() -> new ApiException("Supplier invoice not found"));
        authorizeInvoiceStore(invoice);
        return toSupplierInvoiceResponse(invoice);
    }

    @Transactional
    public PurchasingWorkflowDtos.SupplierInvoiceResponse createSupplierInvoice(
            PurchasingWorkflowDtos.SupplierInvoiceRequest request) {
        // A bill with no goods receipt receives its stock now. Everything that must be locked and checked for that - the
        // purchase order, its lines, the products, the stock rows - is locked and checked FIRST, before the bill is
        // built or saved, so the plain reads below return the freshly locked rows (the persistence context already
        // holds them) and nothing is written until every check has passed. null: the bill receives nothing.
        DirectReceiptPlan plan = lockAndPlanDirectReceipt(request);
        SupplierInvoice invoice = new SupplierInvoice();
        applySupplierInvoice(invoice, request, null);
        recalculateSupplierInvoiceBalanceAndStatus(invoice);
        SupplierInvoice saved = supplierInvoiceRepository.save(invoice);
        if (plan != null && shouldReceiveOnInvoiceSubmit(saved)) {
            receiveInvoiceIntoStock(saved, plan);
            saved = supplierInvoiceRepository.save(saved);
        }
        purchaseActivityService.log("BILL", saved.getId(), "CREATE", "Supplier bill created");
        if (saved.getPurchaseOrder() != null) {
            purchaseActivityService.log("PO", saved.getPurchaseOrder().getId(), "BILL",
                    "Supplier bill linked: " + saved.getInvoiceNumber());
        }
        return toSupplierInvoiceResponse(saved);
    }

    @Transactional
    public PurchasingWorkflowDtos.SupplierInvoiceResponse updateSupplierInvoice(Long id,
            PurchasingWorkflowDtos.SupplierInvoiceRequest request) {
        SupplierInvoice invoice = supplierInvoiceRepository.findById(id)
                .orElseThrow(() -> new ApiException("Supplier invoice not found"));
        // Authorize the bill's CURRENT store before anything about it (its status, its lines) is acted on.
        Store currentStore = authorizeInvoiceStore(invoice);
        if (List.of("PAID", "VOID").contains(invoice.getStatus())) {
            throw new ApiException("Paid or void supplier invoices cannot be edited");
        }
        if (invoice.isStockApplied() && invoice.getGoodsReceipt() == null) {
            throw new ApiException("Direct-received supplier bills cannot be edited after posting");
        }
        applySupplierInvoice(invoice, request, currentStore);
        if (invoice.getPaidAmount() == null) {
            invoice.setPaidAmount(BigDecimal.ZERO);
        }
        if (invoice.getPaidAmount().compareTo(invoice.getTotalAmount()) > 0) {
            throw new ApiException("Paid amount cannot exceed the updated invoice total");
        }
        recalculateSupplierInvoiceBalanceAndStatus(invoice);
        SupplierInvoice saved = supplierInvoiceRepository.save(invoice);
        purchaseActivityService.log("BILL", saved.getId(), "UPDATE", "Supplier bill updated");
        return toSupplierInvoiceResponse(saved);
    }

    @Transactional
    public PurchasingWorkflowDtos.SupplierInvoiceResponse voidSupplierInvoice(Long id) {
        SupplierInvoice invoice = supplierInvoiceRepository.findById(id)
                .orElseThrow(() -> new ApiException("Supplier invoice not found"));
        authorizeInvoiceStore(invoice);
        if ("VOID".equalsIgnoreCase(invoice.getStatus())) {
            return toSupplierInvoiceResponse(invoice);
        }
        ensureSupplierInvoiceCanBeRemoved(invoice);
        reverseDirectSupplierBillStock(invoice, "Void supplier bill " + invoice.getInvoiceNumber());
        invoice.setPaidAmount(BigDecimal.ZERO);
        invoice.setOutstandingAmount(BigDecimal.ZERO);
        invoice.setStatus("VOID");
        SupplierInvoice saved = supplierInvoiceRepository.save(invoice);
        purchaseActivityService.log("BILL", saved.getId(), "VOID", "Supplier bill voided");
        return toSupplierInvoiceResponse(saved);
    }

    @Transactional
    public void deleteSupplierInvoice(Long id) {
        SupplierInvoice invoice = supplierInvoiceRepository.findById(id)
                .orElseThrow(() -> new ApiException("Supplier invoice not found"));
        authorizeInvoiceStore(invoice);
        ensureSupplierInvoiceCanBeRemoved(invoice);
        reverseDirectSupplierBillStock(invoice, "Delete supplier bill " + invoice.getInvoiceNumber());
        purchaseActivityService.log("BILL", invoice.getId(), "DELETE", "Supplier bill deleted");
        supplierInvoiceRepository.delete(invoice);
    }

    @Transactional(readOnly = true)
    public List<PurchasingWorkflowDtos.SupplierPaymentResponse> listSupplierPayments() {
        StoreScopeGuard.ListScope scope = storeScope.listScope(null, "supplier payment");
        return storeScope.filterRows(scope, supplierPaymentRepository.findAll(),
                        p -> p.getSupplierInvoice() == null || p.getSupplierInvoice().getStore() == null
                                ? null
                                : p.getSupplierInvoice().getStore().getId())
                .stream().map(this::toSupplierPaymentResponse).toList();
    }

    @Transactional(readOnly = true)
    public Page<PurchasingWorkflowDtos.SupplierPaymentResponse> listSupplierPaymentsPage(
            String query,
            Long supplierId,
            LocalDate from,
            LocalDate to,
            Pageable pageable) {
        StoreScopeGuard.ListScope scope = storeScope.listScope(null, "supplier payment");
        Specification<SupplierPayment> base = supplierPaymentSpec(query, supplierId, from, to);
        StoreScopeGuard.QueryScope qs = storeScope.queryScope(scope);
        if (qs != null) {
            base = base.and((root, q, cb) -> {
                var store = root.join("supplierInvoice").join("store", jakarta.persistence.criteria.JoinType.LEFT);
                var inSet = store.get("id").in(qs.storeIds());
                return qs.includeUnassigned() ? cb.or(inSet, store.get("id").isNull()) : inSet;
            });
        }
        return supplierPaymentRepository.findAll(base, pageable)
                .map(this::toSupplierPaymentResponse);
    }

    @Transactional(readOnly = true)
    public PurchasingWorkflowDtos.SupplierPaymentResponse getSupplierPayment(Long id) {
        SupplierPayment payment = supplierPaymentRepository.findById(id)
                .orElseThrow(() -> new ApiException("Supplier payment not found"));
        if (payment.getSupplierInvoice() != null) {
            authorizeInvoiceStore(payment.getSupplierInvoice());
        }
        return toSupplierPaymentResponse(payment);
    }

    @Transactional
    public PurchasingWorkflowDtos.SupplierPaymentResponse createSupplierPayment(
            PurchasingWorkflowDtos.SupplierPaymentRequest request) {
        SupplierInvoice invoice = supplierInvoiceRepository.findById(request.getSupplierInvoiceId())
                .orElseThrow(() -> new ApiException("Supplier invoice not found"));
        // the payment belongs to the bill's store - the request carries no store of its own to trust
        authorizeInvoiceStore(invoice);
        if (request.getAmount() == null || request.getAmount().compareTo(BigDecimal.ZERO) <= 0) {
            throw new ApiException("Payment amount must be greater than zero");
        }
        if ("VOID".equalsIgnoreCase(invoice.getStatus())) {
            throw new ApiException("Void supplier bills cannot be paid");
        }
        if (invoice.getOutstandingAmount().compareTo(BigDecimal.ZERO) <= 0) {
            throw new ApiException("Supplier invoice has no remaining balance");
        }
        if (request.getAmount().compareTo(invoice.getOutstandingAmount()) > 0) {
            throw new ApiException("Payment amount cannot exceed the remaining balance");
        }
        SupplierPayment payment = new SupplierPayment();
        payment.setSupplierInvoice(invoice);
        payment.setAmount(request.getAmount());
        payment.setPaidAt(request.getPaidAt() != null ? request.getPaidAt() : Instant.now());
        payment.setReference(request.getReference());
        payment.setPaymentMethod(request.getPaymentMethod());
        payment.setNotes(request.getNotes());
        payment.setStatus("POSTED");
        applySupplierPayment(invoice, request.getAmount());
        supplierInvoiceRepository.save(invoice);
        SupplierPayment saved = supplierPaymentRepository.save(payment);
        purchaseActivityService.log("PAYMENT", saved.getId(), "POST", "Supplier payment posted");
        purchaseActivityService.log("BILL", invoice.getId(), "PAY", "Payment posted: " + request.getAmount());
        return toSupplierPaymentResponse(saved);
    }

    @Transactional
    public PurchasingWorkflowDtos.SupplierPaymentResponse updateSupplierPayment(Long id,
            PurchasingWorkflowDtos.SupplierPaymentRequest request) {
        SupplierPayment payment = supplierPaymentRepository.findById(id)
                .orElseThrow(() -> new ApiException("Supplier payment not found"));
        SupplierInvoice currentInvoice = payment.getSupplierInvoice();
        Store paymentStore = authorizeInvoiceStore(currentInvoice);
        SupplierInvoice targetInvoice = supplierInvoiceRepository.findById(request.getSupplierInvoiceId())
                .orElseThrow(() -> new ApiException("Supplier invoice not found"));
        // a payment may be re-pointed at another bill only inside the same store, and only by someone who may use it
        Store targetStore = authorizeInvoiceStore(targetInvoice);
        if (!paymentStore.getId().equals(targetStore.getId())) {
            throw new ApiException("A supplier payment cannot be moved to a bill of another store");
        }
        if (request.getAmount() == null || request.getAmount().compareTo(BigDecimal.ZERO) <= 0) {
            throw new ApiException("Payment amount must be greater than zero");
        }
        if ("VOID".equalsIgnoreCase(targetInvoice.getStatus())) {
            throw new ApiException("Void supplier bills cannot be paid");
        }

        reverseSupplierPayment(currentInvoice, payment.getAmount());
        BigDecimal targetRemainingBeforePayment = targetInvoice.getOutstandingAmount();
        if (request.getAmount().compareTo(targetRemainingBeforePayment) > 0) {
            applySupplierPayment(currentInvoice, payment.getAmount());
            throw new ApiException("Payment amount cannot exceed the remaining balance");
        }

        payment.setSupplierInvoice(targetInvoice);
        payment.setAmount(request.getAmount());
        payment.setPaidAt(request.getPaidAt() != null ? request.getPaidAt() : payment.getPaidAt());
        payment.setReference(request.getReference());
        payment.setPaymentMethod(request.getPaymentMethod());
        payment.setNotes(request.getNotes());
        payment.setStatus("POSTED");
        applySupplierPayment(targetInvoice, request.getAmount());
        supplierInvoiceRepository.save(currentInvoice);
        supplierInvoiceRepository.save(targetInvoice);
        SupplierPayment saved = supplierPaymentRepository.save(payment);
        purchaseActivityService.log("PAYMENT", saved.getId(), "UPDATE", "Supplier payment updated");
        purchaseActivityService.log("BILL", targetInvoice.getId(), "PAYMENT_UPDATE", "Payment updated: " + request.getAmount());
        return toSupplierPaymentResponse(saved);
    }

    @Transactional
    public void deleteSupplierPayment(Long id) {
        SupplierPayment payment = supplierPaymentRepository.findById(id)
                .orElseThrow(() -> new ApiException("Supplier payment not found"));
        SupplierInvoice invoice = payment.getSupplierInvoice();
        authorizeInvoiceStore(invoice);
        reverseSupplierPayment(invoice, payment.getAmount());
        supplierInvoiceRepository.save(invoice);
        purchaseActivityService.log("PAYMENT", payment.getId(), "DELETE", "Supplier payment deleted");
        purchaseActivityService.log("BILL", invoice.getId(), "PAYMENT_DELETE", "Payment deleted: " + payment.getAmount());
        supplierPaymentRepository.delete(payment);
    }

    @Transactional(readOnly = true)
    public List<PurchasingWorkflowDtos.PurchaseReturnResponse> listPurchaseReturns(Long storeFilter) {
        StoreScopeGuard.ListScope scope = storeScope.listScope(storeFilter, "purchase return");
        return storeScope.filterRows(scope, purchaseReturnRepository.findAll(), r -> r.getStore() == null ? null : r.getStore().getId())
                .stream().map(this::toPurchaseReturnResponse).toList();
    }

    @Transactional(readOnly = true)
    public PurchasingWorkflowDtos.PurchaseReturnResponse getPurchaseReturn(Long id) {
        PurchaseReturn purchaseReturn = purchaseReturnRepository.findById(id)
                .orElseThrow(() -> new ApiException("Purchase return not found"));
        if (purchaseReturn.getStore() != null) {
            storeAccess.requireStoreAccess(purchaseReturn.getStore().getId());
        }
        return toPurchaseReturnResponse(purchaseReturn);
    }

    @Transactional
    public PurchasingWorkflowDtos.PurchaseReturnResponse createPurchaseReturn(
            PurchasingWorkflowDtos.PurchaseReturnRequest request) {
        PurchaseReturn purchaseReturn = new PurchaseReturn();
        Supplier supplier = supplierRepository.findById(request.getSupplierId())
                .orElseThrow(() -> new ApiException("Supplier not found"));
        GoodsReceipt goodsReceipt = request.getGoodsReceiptId() == null ? null
                : goodsReceiptRepository.findById(request.getGoodsReceiptId())
                        .orElseThrow(() -> new ApiException("Goods receipt not found"));
        SupplierInvoice invoice = request.getSupplierInvoiceId() == null ? null
                : supplierInvoiceRepository.findById(request.getSupplierInvoiceId())
                        .orElseThrow(() -> new ApiException("Supplier invoice not found"));
        // sent store, else the goods receipt's store, else the caller's own store (400 when none or several)
        Long returnStoreId = request.getStoreId() != null ? request.getStoreId()
                : goodsReceipt != null && goodsReceipt.getStore() != null ? goodsReceipt.getStore().getId() : null;
        Store store = resolveStore(returnStoreId, "purchase return");
        purchaseReturn.setSupplier(supplier);
        purchaseReturn.setGoodsReceipt(goodsReceipt);
        purchaseReturn.setSupplierInvoice(invoice);
        purchaseReturn.setStore(store);
        purchaseReturn.setStatus("POSTED");
        purchaseReturn.setReturnDate(request.getReturnDate());
        purchaseReturn.setNotes(request.getNotes());
        purchaseReturn.setLines(new ArrayList<>());
        if (request.getLines() == null || request.getLines().isEmpty()) {
            throw new ApiException("Add at least one return line");
        }
        BigDecimal total = BigDecimal.ZERO;
        for (PurchasingWorkflowDtos.PurchaseDocumentLineRequest lineRequest : request.getLines()) {
            if (lineRequest.getQuantity() == null || lineRequest.getQuantity().compareTo(BigDecimal.ZERO) <= 0) {
                throw new ApiException("Return quantity must be greater than zero");
            }
            QuantityMath.requireDocumentQuantity(lineRequest.getQuantity(), "Return quantity");
            if (lineRequest.getUnitCost() == null || lineRequest.getUnitCost().compareTo(BigDecimal.ZERO) < 0) {
                throw new ApiException("Unit cost cannot be negative");
            }
            Product product = productRepository.findById(lineRequest.getProductId())
                    .orElseThrow(() -> new ApiException("Product not found"));
            QuantityMath.requireUnitQuantity(lineRequest.getQuantity(), "Return quantity", ProductUnitRules.stockAllowsFraction(product));
            PurchaseReturnLine line = new PurchaseReturnLine();
            line.setPurchaseReturn(purchaseReturn);
            line.setProduct(product);
            line.setQuantity(lineRequest.getQuantity());
            line.setUnitCost(lineRequest.getUnitCost());
            line.setLineTotal(lineRequest.getUnitCost().multiply(lineRequest.getQuantity()));
            purchaseReturn.getLines().add(line);
            total = total.add(line.getLineTotal());
        }
        purchaseReturn.setTotalAmount(total);
        PurchaseReturn saved = purchaseReturnRepository.save(purchaseReturn);
        for (PurchaseReturnLine savedLine : saved.getLines()) {
            removeFromStock(store, savedLine.getProduct(), savedLine.getQuantity(), "PURCHASE_RETURN #" + saved.getId());
        }
        if (invoice != null) {
            invoice.setOutstandingAmount(invoice.getOutstandingAmount().subtract(total));
            if (invoice.getOutstandingAmount().compareTo(BigDecimal.ZERO) < 0) {
                invoice.setOutstandingAmount(BigDecimal.ZERO);
            }
            supplierInvoiceRepository.save(invoice);
        }
        purchaseActivityService.log("RETURN", saved.getId(), "POST", "Purchase return posted");
        if (goodsReceipt != null) {
            purchaseActivityService.log("GRN", goodsReceipt.getId(), "RETURN",
                    "Purchase return posted: #" + saved.getId());
        }
        if (invoice != null) {
            purchaseActivityService.log("BILL", invoice.getId(), "RETURN", "Purchase return posted: #" + saved.getId());
        }
        return toPurchaseReturnResponse(saved);
    }

    private void applyPurchaseOrder(PurchaseOrder order, PurchasingWorkflowDtos.PurchaseOrderRequest request) {
        Supplier supplier = supplierRepository.findById(request.getSupplierId())
                .orElseThrow(() -> new ApiException("Supplier not found"));
        // sent store, else (an edit) the order's own store, else the caller's own store (400 when none or several)
        Store store = resolveStore(request.getStoreId() != null ? request.getStoreId()
                : order.getStore() != null ? order.getStore().getId() : null, "purchase order");
        User representative = request.getPurchaseRepresentativeId() == null ? null
                : userRepository.findById(request.getPurchaseRepresentativeId())
                        .orElseThrow(() -> new ApiException("Purchase representative not found"));
        order.setSupplier(supplier);
        order.setStore(store);
        order.setOrderDeadline(request.getOrderDeadline());
        order.setExpectedArrival(request.getExpectedArrival());
        order.setPurchaseRepresentative(representative);
        order.setTaxRate(request.getTaxRate() == null ? BigDecimal.ZERO : request.getTaxRate());
        order.setNotes(request.getNotes());
        order.getLines().clear();
        if (request.getLines() == null || request.getLines().isEmpty()) {
            throw new ApiException("Add at least one purchase order line");
        }
        BigDecimal subtotal = BigDecimal.ZERO;
        for (PurchasingWorkflowDtos.PurchaseDocumentLineRequest lineRequest : request.getLines()) {
            if (lineRequest.getQuantity() == null || lineRequest.getQuantity().compareTo(BigDecimal.ZERO) <= 0) {
                throw new ApiException("Ordered quantity must be greater than zero");
            }
            QuantityMath.requireDocumentQuantity(lineRequest.getQuantity(), "Ordered quantity");
            if (lineRequest.getUnitCost() == null || lineRequest.getUnitCost().compareTo(BigDecimal.ZERO) < 0) {
                throw new ApiException("Unit cost cannot be negative");
            }
            Product product = productRepository.findById(lineRequest.getProductId())
                    .orElseThrow(() -> new ApiException("Product not found"));
            QuantityMath.requireUnitQuantity(lineRequest.getQuantity(), "Ordered quantity", ProductUnitRules.stockAllowsFraction(product));
            if (!product.isPurchasable() || !product.isTrackInventory()) {
                throw new ApiException(product.getNameEn() + " is not allowed for purchasing");
            }
            PurchaseOrderLine line = new PurchaseOrderLine();
            line.setPurchaseOrder(order);
            line.setProduct(product);
            line.setOrderedQuantity(lineRequest.getQuantity());
            line.setUnitCost(lineRequest.getUnitCost());
            line.setLineTotal(lineRequest.getQuantity().multiply(lineRequest.getUnitCost()));
            order.getLines().add(line);
            subtotal = subtotal.add(line.getLineTotal());
        }
        BigDecimal taxAmount = subtotal.multiply(order.getTaxRate()).setScale(2, RoundingMode.HALF_UP);
        order.setSubtotal(subtotal);
        order.setTaxAmount(taxAmount);
        order.setTotalAmount(subtotal.add(taxAmount));
    }

    private void applyPurchaseRfq(PurchaseRfq rfq, PurchasingWorkflowDtos.PurchaseRfqRequest request) {
        Supplier supplier = request.getSupplierId() == null ? null
                : supplierRepository.findById(request.getSupplierId())
                        .orElseThrow(() -> new ApiException("Supplier not found"));
        Store store = request.getStoreId() == null ? null : resolveStore(request.getStoreId(), "purchase RFQ");
        rfq.setSupplier(supplier);
        rfq.setStore(store);
        rfq.setTargetDate(request.getTargetDate());
        rfq.setRequestReference(request.getRequestReference());
        rfq.setNotes(request.getNotes());
        rfq.getLines().clear();
        if (request.getLines() == null || request.getLines().isEmpty()) {
            throw new ApiException("Add at least one RFQ line");
        }
        BigDecimal subtotal = BigDecimal.ZERO;
        for (PurchasingWorkflowDtos.PurchaseRfqLineRequest lineRequest : request.getLines()) {
            if (lineRequest.getQuantity() == null || lineRequest.getQuantity().compareTo(BigDecimal.ZERO) <= 0) {
                throw new ApiException("Requested quantity must be greater than zero");
            }
            QuantityMath.requireDocumentQuantity(lineRequest.getQuantity(), "Requested quantity");
            Product product = productRepository.findById(lineRequest.getProductId())
                    .orElseThrow(() -> new ApiException("Product not found"));
            QuantityMath.requireUnitQuantity(lineRequest.getQuantity(), "Requested quantity", ProductUnitRules.stockAllowsFraction(product));
            PurchaseRfqLine line = new PurchaseRfqLine();
            line.setPurchaseRfq(rfq);
            line.setProduct(product);
            line.setRequestedQuantity(lineRequest.getQuantity());
            line.setEstimatedUnitCost(
                    lineRequest.getEstimatedUnitCost() == null ? BigDecimal.ZERO : lineRequest.getEstimatedUnitCost());
            line.setLineTotal(line.getRequestedQuantity().multiply(line.getEstimatedUnitCost()));
            line.setLastPurchaseCost(lastPurchaseCostForSupplierProduct(supplier, product));
            line.setLineNote(lineRequest.getLineNote());
            rfq.getLines().add(line);
            subtotal = subtotal.add(line.getLineTotal());
        }
        rfq.setSubtotal(subtotal);
        rfq.setTaxAmount(BigDecimal.ZERO);
        rfq.setTotalAmount(subtotal);
    }

    /**
     * @param requiredStore null when creating; when editing, the bill's current store - the bill may not be re-pointed
     *     at documents of another store (nothing is moved between stores).
     */
    private void applySupplierInvoice(SupplierInvoice invoice, PurchasingWorkflowDtos.SupplierInvoiceRequest request,
            Store requiredStore) {
        // Shape of the text fields first (reveals nothing about any document). The request DTO is validated by the
        // controller; these checks cover the same limits for any caller of the service, and nothing is truncated.
        String invoiceNumber = request.getInvoiceNumber() == null ? "" : request.getInvoiceNumber().trim();
        if (invoiceNumber.isEmpty()) {
            throw new ApiException("Invoice number is required");
        }
        if (invoiceNumber.length() > MAX_INVOICE_NUMBER_LENGTH) {
            throw new ApiException("Invoice number cannot be longer than " + MAX_INVOICE_NUMBER_LENGTH + " characters");
        }
        if (request.getNotes() != null && request.getNotes().length() > MAX_INVOICE_NOTES_LENGTH) {
            throw new ApiException("Notes cannot be longer than " + MAX_INVOICE_NOTES_LENGTH + " characters");
        }
        Supplier supplier = supplierRepository.findById(request.getSupplierId())
                .orElseThrow(() -> new ApiException("Supplier not found"));
        PurchaseOrder order = request.getPurchaseOrderId() == null ? null
                : purchaseOrderRepository.findById(request.getPurchaseOrderId())
                        .orElseThrow(() -> new ApiException("Purchase order not found"));
        GoodsReceipt receipt = request.getGoodsReceiptId() == null ? null
                : goodsReceiptRepository.findById(request.getGoodsReceiptId())
                        .orElseThrow(() -> new ApiException("Goods receipt not found"));
        if (request.getLines() == null || request.getLines().isEmpty()) {
            throw new ApiException("Add at least one supplier invoice line");
        }
        if (order != null && !order.getSupplier().getId().equals(supplier.getId())) {
            throw new ApiException("Purchase order supplier does not match the invoice supplier");
        }
        if (receipt != null && !receipt.getSupplier().getId().equals(supplier.getId())) {
            throw new ApiException("Goods receipt supplier does not match the invoice supplier");
        }
        // Store: authorized and consistent BEFORE the bill is touched.
        Store store = resolveAuthorizedInvoiceStore(request.getStoreId(), order, receipt);
        if (requiredStore != null && !requiredStore.getId().equals(store.getId())) {
            throw new ApiException("A supplier bill cannot be moved to another store");
        }
        // a goods receipt named together with a purchase order must be a receipt OF that order (after the store checks)
        if (receipt != null && order != null && !receipt.getPurchaseOrder().getId().equals(order.getId())) {
            throw new ApiException("Goods receipt does not belong to the purchase order of this supplier bill");
        }
        // One number per supplier, whatever the store and whatever the status (a VOID bill keeps its number reserved).
        // Runs after the caller is authorized for the bill's store, so it can't be used to probe another store's bills,
        // and the answer names nothing about the bill that holds the number. This check gives the friendly early answer;
        // it is not what guarantees uniqueness: two simultaneous requests can both pass it, and the unique index of V158
        // on (supplier_id, invoice_number) stops the loser (see isInvoiceNumberConflict and the controller translation).
        long sameNumber = invoice.getId() == null
                ? supplierInvoiceRepository.countByNumberForSupplier(supplier.getId(), invoiceNumber)
                : supplierInvoiceRepository.countByNumberForSupplierExcluding(supplier.getId(), invoiceNumber, invoice.getId());
        if (sameNumber > 0) {
            throw new ApiException(INVOICE_NUMBER_TAKEN);
        }
        invoice.setSupplier(supplier);
        invoice.setPurchaseOrder(order);
        invoice.setGoodsReceipt(receipt);
        invoice.setInvoiceNumber(invoiceNumber);
        invoice.setInvoiceDate(request.getInvoiceDate());
        invoice.setDueDate(request.getDueDate());
        invoice.setNotes(request.getNotes());
        invoice.getLines().clear();
        invoice.setStore(store);
        BigDecimal subtotal = BigDecimal.ZERO;
        for (PurchasingWorkflowDtos.PurchaseDocumentLineRequest lineRequest : request.getLines()) {
            if (lineRequest.getQuantity() == null || lineRequest.getQuantity().compareTo(BigDecimal.ZERO) <= 0) {
                throw new ApiException("Invoice quantity must be greater than zero");
            }
            QuantityMath.requireDocumentQuantity(lineRequest.getQuantity(), "Invoice quantity");
            if (lineRequest.getUnitCost() == null || lineRequest.getUnitCost().compareTo(BigDecimal.ZERO) < 0) {
                throw new ApiException("Unit cost cannot be negative");
            }
            Product product = productRepository.findById(lineRequest.getProductId())
                    .orElseThrow(() -> new ApiException("Product not found"));
            QuantityMath.requireUnitQuantity(lineRequest.getQuantity(), "Invoice quantity", ProductUnitRules.stockAllowsFraction(product));
            SupplierInvoiceLine line = new SupplierInvoiceLine();
            line.setSupplierInvoice(invoice);
            line.setProduct(product);
            line.setQuantity(lineRequest.getQuantity());
            line.setUnitCost(lineRequest.getUnitCost());
            line.setLineTotal(lineRequest.getQuantity().multiply(lineRequest.getUnitCost()));
            invoice.getLines().add(line);
            subtotal = subtotal.add(line.getLineTotal());
        }
        BigDecimal taxAmount = request.getTaxAmount() == null ? BigDecimal.ZERO : request.getTaxAmount();
        invoice.setSubtotal(subtotal);
        invoice.setTaxAmount(taxAmount);
        invoice.setTotalAmount(subtotal.add(taxAmount));
        invoice.setPaidAmount(safeAmount(invoice.getPaidAmount()));
        invoice.setOutstandingAmount(invoice.getTotalAmount().subtract(invoice.getPaidAmount()));
    }

    /**
     * Every store a new or edited bill names or derives - the requested one, its goods receipt's, its purchase order's -
     * must be one the caller may use ({@link StoreAccessService#requireStoreAccess}: membership, or the store of a bound
     * device; a role grants nothing). Authorization comes FIRST (403, no detail about the other documents) and the
     * consistency rules after it (400). The result is the store the existing rules pick; there is no default store.
     */
    private Store resolveAuthorizedInvoiceStore(Long requestedStoreId, PurchaseOrder order, GoodsReceipt receipt) {
        java.util.TreeSet<Long> named = new java.util.TreeSet<>();
        if (requestedStoreId != null) {
            named.add(requestedStoreId);
        }
        if (receipt != null) {
            named.add(receipt.getStore().getId());
        }
        if (order != null) {
            named.add(order.getStore().getId());
        }
        if (named.isEmpty()) {
            throw new ApiException("Store is required for direct supplier bills");
        }
        for (Long storeId : named) {
            storeAccess.requireStoreAccess(storeId);
        }
        if (receipt != null && order != null && !receipt.getStore().getId().equals(order.getStore().getId())) {
            throw new ApiException("Goods receipt and purchase order must belong to the same store");
        }
        return resolveInvoiceStore(requestedStoreId, order, receipt);
    }

    /**
     * Authorizes the caller for a STORED bill's store and returns it. The bill's own store is authoritative; a legacy bill
     * without one falls back to its goods receipt's, then its purchase order's, and with none of those it cannot be
     * authorized at all. A bill whose linked documents sit in another store is refused rather than guessed at.
     */
    private Store authorizeInvoiceStore(SupplierInvoice invoice) {
        Long storeId = invoice.getStore() != null ? invoice.getStore().getId()
                : invoice.getGoodsReceipt() != null ? invoice.getGoodsReceipt().getStore().getId()
                : invoice.getPurchaseOrder() != null ? invoice.getPurchaseOrder().getStore().getId() : null;
        if (storeId == null) {
            throw new ApiException("Supplier bill has no store, so it cannot be changed. Set its store first.");
        }
        Store store = storeAccess.requireStoreAccess(storeId);
        if ((invoice.getGoodsReceipt() != null && !invoice.getGoodsReceipt().getStore().getId().equals(storeId))
                || (invoice.getPurchaseOrder() != null && !invoice.getPurchaseOrder().getStore().getId().equals(storeId))) {
            throw new ApiException("Supplier bill documents belong to different stores");
        }
        return store;
    }

    private Store resolveInvoiceStore(Long requestedStoreId, PurchaseOrder order, GoodsReceipt receipt) {
        if (receipt != null) {
            if (requestedStoreId != null && !receipt.getStore().getId().equals(requestedStoreId)) {
                throw new ApiException("Goods receipt store does not match the supplier bill store");
            }
            return receipt.getStore();
        }
        if (order != null) {
            if (requestedStoreId != null && !order.getStore().getId().equals(requestedStoreId)) {
                throw new ApiException("Purchase order store does not match the supplier bill store");
            }
            return order.getStore();
        }
        if (requestedStoreId == null) {
            throw new ApiException("Store is required for direct supplier bills");
        }
        return storeRepository.findById(requestedStoreId)
                .orElseThrow(() -> new ApiException("Store not found"));
    }

    private boolean shouldReceiveOnInvoiceSubmit(SupplierInvoice invoice) {
        return invoice.getGoodsReceipt() == null && !invoice.isStockApplied();
    }

    /**
     * What a direct bill needs, locked and validated, before it writes anything.
     *
     * @param store the store the stock goes to
     * @param order the locked purchase order, or null for a bill with no purchase order
     * @param orderLines the order's lines, locked, in line-id order (empty without an order)
     * @param targets for each bill line, in request order, the locked order line it fulfils (null without an order)
     * @param products the locked products by id
     * @param stock the locked (or, for a first-ever receipt, new and not yet saved) stock rows by product id
     */
    private record DirectReceiptPlan(Store store, PurchaseOrder order, List<PurchaseOrderLine> orderLines,
            List<PurchaseOrderLine> targets, java.util.Map<Long, Product> products,
            java.util.Map<Long, StockItem> stock) {
    }

    /**
     * For a bill that receives stock (no goods receipt linked): authorizes, locks and validates, writing nothing.
     *
     * <p>Lock order - the order {@link #createGoodsReceipt} uses, so the two serialize on the same purchase order and
     * cannot hold each other's rows: the order's store is read as a scalar and authorized; then the purchase-order row,
     * then its lines by line id; the bill's lines are checked against those locked rows; then every product in
     * ASCENDING id, each product row followed by its stock row in the store (a missing stock row is created under its
     * product's lock). With no purchase order only the product / stock locks apply. Returns null for a bill that has a
     * goods receipt, which never receives stock itself.
     */
    private DirectReceiptPlan lockAndPlanDirectReceipt(PurchasingWorkflowDtos.SupplierInvoiceRequest request) {
        if (request.getGoodsReceiptId() != null) {
            return null;
        }
        if (request.getLines() == null || request.getLines().isEmpty()) {
            throw new ApiException("Add at least one supplier invoice line");
        }
        Long orderId = request.getPurchaseOrderId();
        Store store;
        PurchaseOrder order = null;
        List<PurchaseOrderLine> orderLines = List.of();
        if (orderId == null) {
            if (request.getStoreId() == null) {
                throw new ApiException("Store is required for direct supplier bills");
            }
            store = storeAccess.requireStoreAccess(request.getStoreId());
        } else {
            // The order is read as a scalar, NOT loaded: an entity loaded here would be cached with pre-lock state.
            Long orderStoreId = purchaseOrderRepository.findStoreIdById(orderId)
                    .orElseThrow(() -> new ApiException("Purchase order not found"));
            java.util.TreeSet<Long> named = new java.util.TreeSet<>();
            named.add(orderStoreId);
            if (request.getStoreId() != null) {
                named.add(request.getStoreId());
            }
            Store orderStore = null;
            for (Long storeId : named) {
                Store authorized = storeAccess.requireStoreAccess(storeId);
                if (storeId.equals(orderStoreId)) {
                    orderStore = authorized;
                }
            }
            if (request.getStoreId() != null && !request.getStoreId().equals(orderStoreId)) {
                throw new ApiException("Purchase order store does not match the supplier bill store");
            }
            store = orderStore;
            Supplier supplier = supplierRepository.findById(request.getSupplierId())
                    .orElseThrow(() -> new ApiException("Supplier not found"));
            order = purchaseOrderRepository.findByIdForUpdate(orderId)
                    .orElseThrow(() -> new ApiException("Purchase order not found"));
            if (!order.getSupplier().getId().equals(supplier.getId())) {
                throw new ApiException("Purchase order supplier does not match the invoice supplier");
            }
            if (!List.of("APPROVED", "PARTIALLY_RECEIVED").contains(order.getStatus())) {
                throw new ApiException("Only approved purchase orders can be received");
            }
            orderLines = purchaseOrderLineRepository.findByPurchaseOrderIdForUpdate(order.getId());
        }

        // Check every bill line against the locked, current order lines before anything is changed.
        java.util.Map<Long, PurchaseOrderLine> orderLinesById = new java.util.LinkedHashMap<>();
        java.util.Map<Long, List<PurchaseOrderLine>> orderLinesByProduct = new java.util.HashMap<>();
        for (PurchaseOrderLine orderLine : orderLines) {
            orderLinesById.put(orderLine.getId(), orderLine);
            orderLinesByProduct.computeIfAbsent(orderLine.getProduct().getId(), k -> new ArrayList<>()).add(orderLine);
        }
        List<PurchaseOrderLine> targets = order == null ? null : new ArrayList<>();
        java.util.Set<Long> namedOrderLines = new java.util.HashSet<>();
        java.util.Map<Long, BigDecimal> requestedByOrderLine = new java.util.LinkedHashMap<>();
        java.util.TreeSet<Long> productIds = new java.util.TreeSet<>();
        for (PurchasingWorkflowDtos.PurchaseDocumentLineRequest lineRequest : request.getLines()) {
            if (lineRequest.getQuantity() == null || lineRequest.getQuantity().compareTo(BigDecimal.ZERO) <= 0) {
                throw new ApiException("Invoice quantity must be greater than zero");
            }
            QuantityMath.requireDocumentQuantity(lineRequest.getQuantity(), "Invoice quantity");
            if (lineRequest.getUnitCost() == null || lineRequest.getUnitCost().compareTo(BigDecimal.ZERO) < 0) {
                throw new ApiException("Unit cost cannot be negative");
            }
            productIds.add(lineRequest.getProductId());
            if (order == null) {
                continue;
            }
            PurchaseOrderLine target;
            if (lineRequest.getPurchaseOrderLineId() != null) {
                // an exact line: it must be on THIS order, for THIS product, and named only once
                target = orderLinesById.get(lineRequest.getPurchaseOrderLineId());
                if (target == null) {
                    throw new ApiException("Purchase order line not found");
                }
                if (!target.getProduct().getId().equals(lineRequest.getProductId())) {
                    throw new ApiException("Supplier bill line product does not match the purchase order line");
                }
                if (!namedOrderLines.add(target.getId())) {
                    throw new ApiException("A purchase order line can appear only once in a supplier bill");
                }
            } else {
                // no line named: only an unambiguous product match is accepted - never "the first one"
                List<PurchaseOrderLine> matches = orderLinesByProduct.getOrDefault(lineRequest.getProductId(), List.of());
                if (matches.isEmpty()) {
                    throw new ApiException("A supplier bill line is for a product that is not on the purchase order");
                }
                if (matches.size() > 1) {
                    throw new ApiException("The purchase order has several lines for this product; name the purchase order line");
                }
                target = matches.get(0);
            }
            QuantityMath.requireUnitQuantity(lineRequest.getQuantity(), "Invoice quantity",
                    ProductUnitRules.stockAllowsFraction(target.getProduct()));
            targets.add(target);
            requestedByOrderLine.merge(target.getId(), lineRequest.getQuantity(), BigDecimal::add);
        }
        // the total asked of each order line - however many bill lines name it - against what is still outstanding
        for (java.util.Map.Entry<Long, BigDecimal> asked : requestedByOrderLine.entrySet()) {
            PurchaseOrderLine orderLine = orderLinesById.get(asked.getKey());
            BigDecimal open = orderLine.getOrderedQuantity().subtract(orderLine.getReceivedQuantity());
            if (asked.getValue().compareTo(open) > 0) {
                throw new ApiException("Received quantity exceeds open quantity");
            }
        }

        // Product row, then its stock row, in ascending product id - each distinct product once.
        java.util.Map<Long, Product> products = new java.util.HashMap<>();
        java.util.Map<Long, StockItem> stock = new java.util.HashMap<>();
        for (Long productId : productIds) {
            Product product = productRepository.findByIdForUpdate(productId)
                    .orElseThrow(() -> new ApiException("Product not found"));
            if (order != null && !(product.isPurchasable() && product.isTrackInventory())) {
                throw new ApiException(product.getNameEn() + " is not allowed for purchasing");
            }
            products.put(productId, product);
            stock.put(productId, stockItemRepository.findByProductIdAndStoreIdForUpdate(productId, store.getId())
                    .orElseGet(() -> newStockItem(store, product)));
        }
        return new DirectReceiptPlan(store, order, orderLines, targets, products, stock);
    }

    /** Applies a planned direct receipt: stock, cost and movements per bill line, then the order lines and status. */
    private void receiveInvoiceIntoStock(SupplierInvoice invoice, DirectReceiptPlan plan) {
        if (invoice.getStore() == null) {
            throw new ApiException("Store is required before receiving a supplier bill into stock");
        }
        List<SupplierInvoiceLine> lines = invoice.getLines();
        for (SupplierInvoiceLine line : lines) {
            Long productId = line.getProduct().getId();
            applyReceiptToStock(plan.stock().get(productId), invoice.getStore(), plan.products().get(productId),
                    line.getQuantity(), line.getUnitCost(), "Supplier bill " + invoice.getInvoiceNumber());
        }
        invoice.setStockApplied(true);
        if (plan.order() == null) {
            return;
        }
        for (int i = 0; i < lines.size(); i++) {
            PurchaseOrderLine orderLine = plan.targets().get(i);
            orderLine.setReceivedQuantity(orderLine.getReceivedQuantity().add(lines.get(i).getQuantity()));
        }
        updatePurchaseOrderReceiptStatus(plan.order(), plan.orderLines());
        purchaseOrderRepository.save(plan.order());
    }

    private void ensureSupplierInvoiceCanBeRemoved(SupplierInvoice invoice) {
        if (invoice.getPaidAmount() != null && invoice.getPaidAmount().compareTo(BigDecimal.ZERO) > 0) {
            throw new ApiException("Supplier bill has payments. Void or delete the payments before changing the bill.");
        }
        if (supplierPaymentRepository.existsBySupplierInvoiceId(invoice.getId())) {
            throw new ApiException("Supplier bill has payment history. Void or delete the payments before changing the bill.");
        }
    }

    private void reverseDirectSupplierBillStock(SupplierInvoice invoice, String reason) {
        if (!invoice.isStockApplied() || invoice.getGoodsReceipt() != null) {
            return;
        }
        if (invoice.getStore() == null) {
            throw new ApiException("Supplier bill store is missing; stock cannot be reversed");
        }
        for (SupplierInvoiceLine line : invoice.getLines()) {
            removeFromStock(invoice.getStore(), line.getProduct(), line.getQuantity(), reason);
        }
        invoice.setStockApplied(false);
    }

    private void applySupplierPayment(SupplierInvoice invoice, BigDecimal amount) {
        invoice.setPaidAmount(safeAmount(invoice.getPaidAmount()).add(amount));
        recalculateSupplierInvoiceBalanceAndStatus(invoice);
    }

    private void reverseSupplierPayment(SupplierInvoice invoice, BigDecimal amount) {
        invoice.setPaidAmount(safeAmount(invoice.getPaidAmount()).subtract(amount));
        if (invoice.getPaidAmount().compareTo(BigDecimal.ZERO) < 0) {
            invoice.setPaidAmount(BigDecimal.ZERO);
        }
        recalculateSupplierInvoiceBalanceAndStatus(invoice);
    }

    private void recalculateSupplierInvoiceBalanceAndStatus(SupplierInvoice invoice) {
        BigDecimal totalAmount = safeAmount(invoice.getTotalAmount());
        BigDecimal paidAmount = safeAmount(invoice.getPaidAmount());
        if (paidAmount.compareTo(totalAmount) > 0) {
            paidAmount = totalAmount;
        }
        BigDecimal outstandingAmount = totalAmount.subtract(paidAmount);
        if (outstandingAmount.compareTo(BigDecimal.ZERO) < 0) {
            outstandingAmount = BigDecimal.ZERO;
        }
        invoice.setTotalAmount(totalAmount);
        invoice.setPaidAmount(paidAmount);
        invoice.setOutstandingAmount(outstandingAmount);
        if ("VOID".equalsIgnoreCase(invoice.getStatus())) {
            return;
        }
        if (outstandingAmount.compareTo(BigDecimal.ZERO) <= 0) {
            invoice.setStatus("PAID");
        } else if (paidAmount.compareTo(BigDecimal.ZERO) > 0) {
            invoice.setStatus("PARTIAL");
        } else {
            invoice.setStatus("OPEN");
        }
    }

    private BigDecimal safeAmount(BigDecimal amount) {
        return amount == null ? BigDecimal.ZERO : amount;
    }

    /**
     * The store of a purchasing document: the one named, else the caller's own store (400 when they have none or several -
     * there is no "store 1" fallback), authorized for the caller (AUDIT logs a store the caller may not use, ENFORCE refuses it).
     */
    private Store resolveStore(Long requestedStoreId, String what) {
        return storeScope.resolveForWrite(requestedStoreId, what);
    }

    @Transactional(readOnly = true)
    public PurchasingWorkflowDtos.PurchaseDashboardResponse purchasingDashboard() {
        List<StockItem> lowStockItems = stockItemRepository.findLowStockItems(PageRequest.of(0, 8));

        PurchasingWorkflowDtos.PurchaseDashboardResponse response = new PurchasingWorkflowDtos.PurchaseDashboardResponse();
        response.setOpenRfqs(toDashboardCount(purchaseRfqRepository.countByStatusIn(List.of("DRAFT", "SUBMITTED", "APPROVED"))));
        response.setPendingApprovals(toDashboardCount(
                purchaseRfqRepository.countByStatus("SUBMITTED")
                        + purchaseOrderRepository.countByStatus("SUBMITTED")));
        response.setPendingReceipts(toDashboardCount(
                purchaseOrderRepository.countByStatusIn(List.of("APPROVED", "PARTIALLY_RECEIVED"))));
        response.setUnpaidVendorBills(toDashboardCount(supplierInvoiceRepository.countOpenPayables()));
        response.setOverdueAp(supplierInvoiceRepository.sumOverdueOpenPayables(BusinessTime.today()));
        response.setLowStockItems(lowStockItems.stream().map(item -> {
            PurchasingWorkflowDtos.LowStockItem lowStockItem = new PurchasingWorkflowDtos.LowStockItem();
            lowStockItem.setProductId(item.getProduct().getId());
            lowStockItem.setProductNameEn(item.getProduct().getNameEn());
            lowStockItem.setStoreId(item.getStore().getId());
            lowStockItem.setStockUnitCode(
                    item.getProduct().getStockUnit() != null ? item.getProduct().getStockUnit().getCode() : "EACH");
            lowStockItem.setQuantity(item.getQuantity());
            lowStockItem.setLowStockThreshold(item.getLowStockThreshold());
            lowStockItem.setStoreName(item.getStore().getName());
            return lowStockItem;
        }).toList());
        response.setQueues(List.of(
                queueItem("rfq", "Needs RFQ", response.getOpenRfqs(), "RFQ"),
                queueItem("approval", "Awaiting Approval", response.getPendingApprovals(), "RFQ"),
                queueItem("receive", "Ready to Receive", response.getPendingReceipts(), "GRN"),
                queueItem("bill", "Bills to Record", response.getPendingReceipts(), "INVOICE"),
                queueItem("pay", "Bills to Pay", response.getUnpaidVendorBills(), "PAYMENT")));
        return response;
    }

    private int toDashboardCount(long count) {
        return Math.toIntExact(Math.min(Integer.MAX_VALUE, count));
    }

    @Transactional(readOnly = true)
    public List<PurchasingWorkflowDtos.PurchaseActivityResponse> listActivities(String documentType, Long documentId) {
        return purchaseActivityService.list(documentType, documentId);
    }

    @Transactional(readOnly = true)
    public PurchasingWorkflowDtos.PurchaseMatchWarningResponse invoiceMatchWarnings(Long invoiceId) {
        SupplierInvoice invoice = supplierInvoiceRepository.findById(invoiceId)
                .orElseThrow(() -> new ApiException("Supplier invoice not found"));
        List<String> warnings = new ArrayList<>();
        PurchaseOrder order = invoice.getPurchaseOrder();
        GoodsReceipt receipt = invoice.getGoodsReceipt();
        boolean directBillReceipt = receipt == null && invoice.isStockApplied();
        for (SupplierInvoiceLine line : invoice.getLines()) {
            BigDecimal poQty = order == null ? null
                    : order.getLines().stream()
                            .filter(poLine -> poLine.getProduct().getId().equals(line.getProduct().getId()))
                            .map(PurchaseOrderLine::getOrderedQuantity)
                            .reduce(BigDecimal.ZERO, BigDecimal::add);
            BigDecimal grnQty = receipt == null ? null
                    : receipt.getLines().stream()
                            .filter(grnLine -> grnLine.getProduct().getId().equals(line.getProduct().getId()))
                            .map(GoodsReceiptLine::getReceivedQuantity)
                            .reduce(BigDecimal.ZERO, BigDecimal::add);
            if (poQty == null) {
                if (!directBillReceipt) {
                    warnings.add(line.getProduct().getNameEn() + ": bill without linked purchase order line");
                }
            } else if (line.getQuantity().compareTo(poQty) > 0) {
                warnings.add(line.getProduct().getNameEn() + ": billed quantity exceeds ordered quantity");
            }
            if (grnQty == null) {
                if (!directBillReceipt) {
                    warnings.add(line.getProduct().getNameEn() + ": bill without goods receipt");
                }
            } else if (line.getQuantity().compareTo(grnQty) > 0) {
                warnings.add(line.getProduct().getNameEn() + ": billed quantity exceeds received quantity");
            } else if (grnQty.compareTo(line.getQuantity()) > 0) {
                warnings.add(line.getProduct().getNameEn() + ": receipt quantity is greater than billed quantity");
            }
        }
        PurchasingWorkflowDtos.PurchaseMatchWarningResponse response = new PurchasingWorkflowDtos.PurchaseMatchWarningResponse();
        response.setSupplierInvoiceId(invoiceId);
        response.setWarnings(warnings.stream().distinct().toList());
        return response;
    }

    private StockItem newStockItem(Store store, Product product) {
        StockItem item = new StockItem();
        item.setProduct(product);
        item.setStore(store);
        item.setQuantity(BigDecimal.ZERO);
        item.setLowStockThreshold(product.getLowStockThreshold());
        return item;
    }

    /**
     * Adds {@code quantity} to {@code stockItem}, folds {@code unitCost} into the product's weighted-average cost
     * (rounded to 2 decimals) and records the movement. Shared by the goods receipt and the direct supplier bill; both
     * pass a stock row and a product they have locked ({@link #lockAndPlanDirectReceipt} for the bill).
     */
    private void applyReceiptToStock(StockItem stockItem, Store store, Product product, BigDecimal quantity,
            BigDecimal unitCost, String reason) {
        // The cost is weighted by the total on hand in ALL stores (one cost per product), read before this receipt is added.
        BigDecimal onHandBefore = stockItemRepository.totalOnHandLocked(product.getId());
        BigDecimal previousQty = stockItem.getQuantity();
        BigDecimal nextQty = previousQty.add(quantity);
        stockItem.setQuantity(nextQty);
        stockItem.setLowStockThreshold(product.getLowStockThreshold());
        stockItemRepository.save(stockItem);
        if (stockBatchService != null) {
            stockBatchService.receiveIfTrackedOrSpecified(store, product, quantity, null, null, null, unitCost);
        }
        product.setCost(WeightedAverageCost.fold(productRepository.findCostForUpdate(product.getId()).orElse(product.getCost()), onHandBefore, quantity, unitCost));
        productRepository.save(product);
        StockMovement movement = new StockMovement();
        movement.setProduct(product);
        movement.setStore(store);
        movement.setMovementType("GRN");
        movement.setQuantity(quantity);
        movement.setReason(reason);
        movement.setCreatedBy(com.kaknnea.pos.util.SecurityUtil.currentUsername());
        stockMovementRepository.save(movement);
    }

    private void removeFromStock(Store store, Product product, BigDecimal quantity, String reason) {
        StockItem stockItem = stockItemRepository.findByProductIdAndStoreIdForUpdate(product.getId(), store.getId())
                .orElseGet(() -> {
                    // If the product was never stocked here, create a zero row so we can go negative
                    // and surface the discrepancy rather than crashing the return
                    StockItem s = new StockItem();
                    s.setProduct(product);
                    s.setStore(store);
                    s.setQuantity(BigDecimal.ZERO);
                    s.setLowStockThreshold(product.getLowStockThreshold());
                    return stockItemRepository.save(s);
                });
        BigDecimal nextQty = stockItem.getQuantity().subtract(quantity);
        if (nextQty.compareTo(BigDecimal.ZERO) < 0) {
            throw new ApiException("Insufficient stock to return " + product.getNameEn());
        }
        stockItem.setQuantity(nextQty);
        stockItemRepository.save(stockItem);
        StockMovement movement = new StockMovement();
        movement.setProduct(product);
        movement.setStore(store);
        movement.setMovementType("PURCHASE_RETURN");
        movement.setQuantity(quantity.negate());
        movement.setReason(reason);
        movement.setCreatedBy(com.kaknnea.pos.util.SecurityUtil.currentUsername());
        stockMovementRepository.save(movement);
    }

    private void updatePurchaseOrderReceiptStatus(PurchaseOrder order) {
        updatePurchaseOrderReceiptStatus(order, order.getLines());
    }

    private void updatePurchaseOrderReceiptStatus(PurchaseOrder order, List<PurchaseOrderLine> lines) {
        boolean allReceived = lines.stream()
                .allMatch(line -> line.getReceivedQuantity().compareTo(line.getOrderedQuantity()) >= 0);
        boolean anyReceived = lines.stream()
                .anyMatch(line -> line.getReceivedQuantity().compareTo(BigDecimal.ZERO) > 0);
        if (allReceived) {
            order.setStatus("RECEIVED");
        } else if (anyReceived) {
            order.setStatus("PARTIALLY_RECEIVED");
        }
    }

    private PurchasingWorkflowDtos.QueueItem queueItem(String key, String label, int count, String actionTab) {
        PurchasingWorkflowDtos.QueueItem item = new PurchasingWorkflowDtos.QueueItem();
        item.setKey(key);
        item.setLabel(label);
        item.setCount(count);
        item.setActionTab(actionTab);
        return item;
    }

    private BigDecimal lastPurchaseCostForSupplierProduct(Supplier supplier, Product product) {
        if (supplier != null) {
            BigDecimal catalogCost = supplier.getId() == null ? null : null;
            List<SupplierInvoice> supplierInvoices = supplierInvoiceRepository.findAll().stream()
                    .filter(invoice -> invoice.getSupplier().getId().equals(supplier.getId()))
                    .toList();
            for (SupplierInvoice invoice : supplierInvoices) {
                BigDecimal match = invoice.getLines().stream()
                        .filter(line -> line.getProduct().getId().equals(product.getId()))
                        .map(SupplierInvoiceLine::getUnitCost)
                        .findFirst()
                        .orElse(null);
                if (match != null) {
                    return match;
                }
            }
            if (catalogCost != null) {
                return catalogCost;
            }
        }
        return product.getCost();
    }

    private String currentActorEmail() {
        var authentication = org.springframework.security.core.context.SecurityContextHolder.getContext()
                .getAuthentication();
        return authentication != null ? authentication.getName() : null;
    }

    private String summarizePurchaseOrderAction(String action, PurchaseOrder order) {
        return switch (action) {
            case "submit" -> "Purchase order submitted for approval";
            case "approve" -> "Purchase order approved";
            case "close" -> "Purchase order closed";
            case "cancel" -> "Purchase order cancelled";
            case "send" -> "Purchase order sent to supplier " + order.getSupplier().getName();
            default -> "Purchase order updated";
        };
    }

    private void assignPoReference(PurchaseOrder po) {
        if (po.getReferenceNumber() == null) {
            po.setReferenceNumber(DocumentNumberUtil.purchaseOrderNumber(po));
            purchaseOrderRepository.save(po);
        }
    }

    private void assignGrnReference(GoodsReceipt grn) {
        if (grn.getReferenceNumber() == null) {
            grn.setReferenceNumber(DocumentNumberUtil.goodsReceiptNumber(grn));
            goodsReceiptRepository.save(grn);
        }
    }

    private PurchasingWorkflowDtos.PurchaseOrderResponse toPurchaseOrderResponse(PurchaseOrder order) {
        PurchasingWorkflowDtos.PurchaseOrderResponse response = new PurchasingWorkflowDtos.PurchaseOrderResponse();
        response.setId(order.getId());
        response.setReferenceNumber(DocumentNumberUtil.purchaseOrderNumber(order));
        response.setSupplierId(order.getSupplier().getId());
        response.setSupplierName(order.getSupplier().getName());
        response.setSupplierEmail(order.getSupplier().getEmail());
        response.setStoreId(order.getStore().getId());
        response.setStoreName(order.getStore().getName());
        response.setStatus(order.getStatus());
        response.setOrderDeadline(order.getOrderDeadline());
        response.setExpectedArrival(order.getExpectedArrival());
        response.setPurchaseRepresentativeId(
                order.getPurchaseRepresentative() != null ? order.getPurchaseRepresentative().getId() : null);
        response.setPurchaseRepresentativeName(
                order.getPurchaseRepresentative() != null ? order.getPurchaseRepresentative().getFullName() : null);
        response.setTaxRate(order.getTaxRate());
        response.setSubtotal(order.getSubtotal());
        response.setTaxAmount(order.getTaxAmount());
        response.setTotalAmount(order.getTotalAmount());
        response.setAttachmentCount(purchaseAttachmentService.count("PO", order.getId()));
        response.setNotes(order.getNotes());
        response.setOrderedAt(order.getOrderedAt());
        response.setApprovedAt(order.getApprovedAt());
        response.setSentAt(order.getSentAt());
        response.setLines(order.getLines().stream().map(this::toLineResponse).toList());
        return response;
    }

    private PurchasingWorkflowDtos.GoodsReceiptResponse toGoodsReceiptResponse(GoodsReceipt receipt) {
        PurchasingWorkflowDtos.GoodsReceiptResponse response = new PurchasingWorkflowDtos.GoodsReceiptResponse();
        response.setId(receipt.getId());
        response.setReferenceNumber(DocumentNumberUtil.goodsReceiptNumber(receipt));
        response.setPurchaseOrderId(receipt.getPurchaseOrder().getId());
        response.setPoReferenceNumber(DocumentNumberUtil.purchaseOrderNumber(receipt.getPurchaseOrder()));
        response.setSupplierId(receipt.getSupplier().getId());
        response.setSupplierName(receipt.getSupplier().getName());
        response.setStoreId(receipt.getStore().getId());
        response.setStoreName(receipt.getStore().getName());
        response.setStatus(receipt.getStatus());
        response.setNotes(receipt.getNotes());
        response.setTotalAmount(receipt.getTotalAmount());
        response.setAttachmentCount(purchaseAttachmentService.count("GRN", receipt.getId()));
        response.setReceivedAt(receipt.getReceivedAt());
        response.setLines(receipt.getLines().stream().map(line -> {
            PurchasingWorkflowDtos.PurchaseDocumentLineResponse lineResponse = new PurchasingWorkflowDtos.PurchaseDocumentLineResponse();
            lineResponse.setId(line.getId());
            try {
                Product product = line.getProduct();
                lineResponse.setProductId(product.getId());
                lineResponse.setProductNameEn(product.getNameEn());
                lineResponse.setProductNameKm(product.getNameKm());
            } catch (EntityNotFoundException | ObjectNotFoundException ex) {
                lineResponse.setProductId(null);
                lineResponse.setProductNameEn("Unknown product");
                lineResponse.setProductNameKm("Unknown product");
            }
            lineResponse.setQuantity(line.getReceivedQuantity());
            lineResponse.setReceivedQuantity(line.getReceivedQuantity());
            lineResponse.setBilledQuantity(BigDecimal.ZERO);
            lineResponse.setReturnedQuantity(BigDecimal.ZERO);
            lineResponse.setUnitCost(line.getUnitCost());
            lineResponse.setLineTotal(line.getLineTotal());
            lineResponse.setTaxAmount(BigDecimal.ZERO);
            lineResponse.setMatchStatus("RECEIVED");
            return lineResponse;
        }).toList());
        return response;
    }

    private PurchasingWorkflowDtos.SupplierInvoiceResponse toSupplierInvoiceResponse(SupplierInvoice invoice) {
        PurchasingWorkflowDtos.SupplierInvoiceResponse response = new PurchasingWorkflowDtos.SupplierInvoiceResponse();
        response.setId(invoice.getId());
        response.setSupplierId(invoice.getSupplier().getId());
        response.setSupplierName(invoice.getSupplier().getName());
        response.setPurchaseOrderId(invoice.getPurchaseOrder() != null ? invoice.getPurchaseOrder().getId() : null);
        response.setPoReferenceNumber(invoice.getPurchaseOrder() != null ? invoice.getPurchaseOrder().getReferenceNumber() : null);
        response.setGoodsReceiptId(invoice.getGoodsReceipt() != null ? invoice.getGoodsReceipt().getId() : null);
        response.setGrnReferenceNumber(invoice.getGoodsReceipt() != null ? invoice.getGoodsReceipt().getReferenceNumber() : null);
        response.setStoreId(invoice.getStore() != null ? invoice.getStore().getId() : null);
        response.setStoreName(invoice.getStore() != null ? invoice.getStore().getName() : null);
        response.setStatus(invoice.getStatus());
        response.setInvoiceNumber(invoice.getInvoiceNumber());
        response.setInvoiceDate(invoice.getInvoiceDate());
        response.setDueDate(invoice.getDueDate());
        response.setSubtotal(invoice.getSubtotal());
        response.setTaxAmount(invoice.getTaxAmount());
        response.setTotalAmount(invoice.getTotalAmount());
        response.setPaidAmount(invoice.getPaidAmount());
        response.setOutstandingAmount(invoice.getOutstandingAmount());
        response.setStockApplied(invoice.isStockApplied());
        response.setAttachmentCount(purchaseAttachmentService.count("BILL", invoice.getId()));
        response.setNotes(invoice.getNotes());
        response.setLines(invoice.getLines().stream().map(line -> {
            PurchasingWorkflowDtos.PurchaseDocumentLineResponse lineResponse = new PurchasingWorkflowDtos.PurchaseDocumentLineResponse();
            lineResponse.setId(line.getId());
            lineResponse.setProductId(line.getProduct().getId());
            lineResponse.setProductNameEn(line.getProduct().getNameEn());
            lineResponse.setProductNameKm(line.getProduct().getNameKm());
            lineResponse.setQuantity(line.getQuantity());
            lineResponse.setReceivedQuantity(line.getQuantity());
            lineResponse.setBilledQuantity(line.getQuantity());
            lineResponse.setReturnedQuantity(BigDecimal.ZERO);
            lineResponse.setUnitCost(line.getUnitCost());
            lineResponse.setLineTotal(line.getLineTotal());
            lineResponse.setTaxAmount(BigDecimal.ZERO);
            lineResponse.setMatchStatus("BILLED");
            return lineResponse;
        }).toList());
        return response;
    }

    private PurchasingWorkflowDtos.SupplierPaymentResponse toSupplierPaymentResponse(SupplierPayment payment) {
        PurchasingWorkflowDtos.SupplierPaymentResponse response = new PurchasingWorkflowDtos.SupplierPaymentResponse();
        response.setId(payment.getId());
        response.setSupplierInvoiceId(payment.getSupplierInvoice().getId());
        response.setInvoiceNumber(payment.getSupplierInvoice().getInvoiceNumber());
        response.setSupplierName(payment.getSupplierInvoice().getSupplier().getName());
        response.setAmount(payment.getAmount());
        response.setPaidAt(payment.getPaidAt());
        response.setReference(payment.getReference());
        response.setPaymentMethod(payment.getPaymentMethod());
        response.setStatus(payment.getStatus());
        response.setAttachmentCount(purchaseAttachmentService.count("PAYMENT", payment.getId()));
        response.setNotes(payment.getNotes());
        return response;
    }

    private PurchasingWorkflowDtos.PurchaseReturnResponse toPurchaseReturnResponse(PurchaseReturn purchaseReturn) {
        PurchasingWorkflowDtos.PurchaseReturnResponse response = new PurchasingWorkflowDtos.PurchaseReturnResponse();
        response.setId(purchaseReturn.getId());
        response.setSupplierId(purchaseReturn.getSupplier().getId());
        response.setSupplierName(purchaseReturn.getSupplier().getName());
        response.setGoodsReceiptId(
                purchaseReturn.getGoodsReceipt() != null ? purchaseReturn.getGoodsReceipt().getId() : null);
        response.setGrnReferenceNumber(
                purchaseReturn.getGoodsReceipt() != null ? purchaseReturn.getGoodsReceipt().getReferenceNumber() : null);
        response.setSupplierInvoiceId(
                purchaseReturn.getSupplierInvoice() != null ? purchaseReturn.getSupplierInvoice().getId() : null);
        response.setStoreId(purchaseReturn.getStore().getId());
        response.setStoreName(purchaseReturn.getStore().getName());
        response.setStatus(purchaseReturn.getStatus());
        response.setReturnDate(purchaseReturn.getReturnDate());
        response.setTotalAmount(purchaseReturn.getTotalAmount());
        response.setAttachmentCount(purchaseAttachmentService.count("RETURN", purchaseReturn.getId()));
        response.setNotes(purchaseReturn.getNotes());
        response.setLines(purchaseReturn.getLines().stream().map(line -> {
            PurchasingWorkflowDtos.PurchaseDocumentLineResponse lineResponse = new PurchasingWorkflowDtos.PurchaseDocumentLineResponse();
            lineResponse.setId(line.getId());
            try {
                Product product = line.getProduct();
                lineResponse.setProductId(product.getId());
                lineResponse.setProductNameEn(product.getNameEn());
                lineResponse.setProductNameKm(product.getNameKm());
            } catch (EntityNotFoundException | ObjectNotFoundException ex) {
                lineResponse.setProductId(null);
                lineResponse.setProductNameEn("Unknown product");
                lineResponse.setProductNameKm("Unknown product");
            }
            lineResponse.setQuantity(line.getQuantity());
            lineResponse.setReceivedQuantity(line.getQuantity());
            lineResponse.setBilledQuantity(BigDecimal.ZERO);
            lineResponse.setReturnedQuantity(line.getQuantity());
            lineResponse.setUnitCost(line.getUnitCost());
            lineResponse.setLineTotal(line.getLineTotal());
            lineResponse.setTaxAmount(BigDecimal.ZERO);
            lineResponse.setMatchStatus("RETURNED");
            return lineResponse;
        }).toList());
        return response;
    }

    private PurchasingWorkflowDtos.PurchaseRfqResponse toPurchaseRfqResponse(PurchaseRfq rfq) {
        PurchasingWorkflowDtos.PurchaseRfqResponse response = new PurchasingWorkflowDtos.PurchaseRfqResponse();
        response.setId(rfq.getId());
        response.setSupplierId(rfq.getSupplier() != null ? rfq.getSupplier().getId() : null);
        response.setSupplierName(rfq.getSupplier() != null ? rfq.getSupplier().getName() : null);
        response.setStoreId(rfq.getStore() != null ? rfq.getStore().getId() : null);
        response.setStoreName(rfq.getStore() != null ? rfq.getStore().getName() : null);
        response.setStatus(rfq.getStatus());
        response.setTargetDate(rfq.getTargetDate());
        response.setRequestReference(rfq.getRequestReference());
        response.setNotes(rfq.getNotes());
        response.setSubtotal(rfq.getSubtotal());
        response.setTaxAmount(rfq.getTaxAmount());
        response.setTotalAmount(rfq.getTotalAmount());
        response.setAttachmentCount(purchaseAttachmentService.count("RFQ", rfq.getId()));
        response.setApprovedAt(rfq.getApprovedAt());
        response.setApprovedByEmail(rfq.getApprovedByEmail());
        response.setLines(rfq.getLines().stream().map(line -> {
            PurchasingWorkflowDtos.PurchaseRfqLineResponse lineResponse = new PurchasingWorkflowDtos.PurchaseRfqLineResponse();
            lineResponse.setId(line.getId());
            try {
                Product product = line.getProduct();
                lineResponse.setProductId(product.getId());
                lineResponse.setProductNameEn(product.getNameEn());
            } catch (EntityNotFoundException | ObjectNotFoundException ex) {
                lineResponse.setProductId(null);
                lineResponse.setProductNameEn("Unknown product");
            }
            lineResponse.setQuantity(line.getRequestedQuantity());
            lineResponse.setEstimatedUnitCost(line.getEstimatedUnitCost());
            lineResponse.setLineTotal(line.getLineTotal());
            lineResponse.setLastPurchaseCost(line.getLastPurchaseCost());
            lineResponse.setLineNote(line.getLineNote());
            return lineResponse;
        }).toList());
        return response;
    }

    private PurchasingWorkflowDtos.PurchaseDocumentLineResponse toLineResponse(PurchaseOrderLine line) {
        PurchasingWorkflowDtos.PurchaseDocumentLineResponse response = new PurchasingWorkflowDtos.PurchaseDocumentLineResponse();
        response.setId(line.getId());
        try {
            Product product = line.getProduct();
            response.setProductId(product.getId());
            response.setProductNameEn(product.getNameEn());
            response.setProductNameKm(product.getNameKm());
        } catch (EntityNotFoundException | ObjectNotFoundException ex) {
            response.setProductId(null);
            response.setProductNameEn("Unknown product");
            response.setProductNameKm("Unknown product");
        }
        response.setQuantity(line.getOrderedQuantity());
        response.setReceivedQuantity(line.getReceivedQuantity());
        response.setBilledQuantity(BigDecimal.ZERO);
        response.setReturnedQuantity(BigDecimal.ZERO);
        response.setUnitCost(line.getUnitCost());
        response.setLineTotal(line.getLineTotal());
        response.setTaxAmount(BigDecimal.ZERO);
        response.setMatchStatus(line.getReceivedQuantity().compareTo(line.getOrderedQuantity()) >= 0 ? "RECEIVED"
                : line.getReceivedQuantity().compareTo(BigDecimal.ZERO) > 0 ? "PARTIAL" : "OPEN");
        return response;
    }

    private Specification<PurchaseOrder> purchaseOrderSpec(
            String query,
            String status,
            Long supplierId,
            LocalDate from,
            LocalDate to) {
        return (root, criteriaQuery, criteriaBuilder) -> {
            List<Predicate> predicates = new ArrayList<>();
            var supplier = root.join("supplier", JoinType.LEFT);
            if (supplierId != null) {
                predicates.add(criteriaBuilder.equal(supplier.get("id"), supplierId));
            }
            if (status != null && !status.isBlank() && !"ALL".equalsIgnoreCase(status)) {
                String normalizedStatus = status.toUpperCase();
                if ("OPEN".equals(normalizedStatus)) {
                    predicates.add(criteriaBuilder.upper(root.get("status")).in("DRAFT", "SUBMITTED", "APPROVED", "PARTIALLY_RECEIVED", "SENT"));
                } else if ("RECEIVING".equals(normalizedStatus)) {
                    predicates.add(criteriaBuilder.upper(root.get("status")).in("APPROVED", "PARTIALLY_RECEIVED"));
                } else {
                    predicates.add(criteriaBuilder.equal(criteriaBuilder.upper(root.get("status")), normalizedStatus));
                }
            }
            if (from != null) {
                predicates.add(criteriaBuilder.greaterThanOrEqualTo(root.get("orderedAt"),
                        from.atStartOfDay(REPORT_ZONE).toInstant()));
            }
            if (to != null) {
                predicates.add(criteriaBuilder.lessThan(root.get("orderedAt"),
                        to.plusDays(1).atStartOfDay(REPORT_ZONE).toInstant()));
            }
            String normalizedQuery = normalizeSearch(query);
            if (normalizedQuery != null) {
                String pattern = "%" + normalizedQuery + "%";
                predicates.add(criteriaBuilder.or(
                        criteriaBuilder.like(criteriaBuilder.lower(supplier.get("name")), pattern),
                        criteriaBuilder.like(criteriaBuilder.lower(root.get("referenceNumber")), pattern),
                        criteriaBuilder.like(criteriaBuilder.lower(root.get("status")), pattern),
                        criteriaBuilder.like(criteriaBuilder.lower(root.get("notes")), pattern),
                        criteriaBuilder.like(criteriaBuilder.lower(criteriaBuilder.concat("po #", root.get("id").as(String.class))), pattern)));
            }
            return criteriaBuilder.and(predicates.toArray(Predicate[]::new));
        };
    }

    private Specification<SupplierInvoice> supplierInvoiceSpec(
            String query,
            String status,
            Long supplierId,
            LocalDate from,
            LocalDate to) {
        return (root, criteriaQuery, criteriaBuilder) -> {
            List<Predicate> predicates = new ArrayList<>();
            var supplier = root.join("supplier", JoinType.LEFT);
            if (supplierId != null) {
                predicates.add(criteriaBuilder.equal(supplier.get("id"), supplierId));
            }
            if (status != null && !status.isBlank() && !"ALL".equalsIgnoreCase(status)) {
                predicates.add(criteriaBuilder.equal(criteriaBuilder.upper(root.get("status")), status.toUpperCase()));
            }
            if (from != null) {
                predicates.add(criteriaBuilder.greaterThanOrEqualTo(root.get("invoiceDate"), from));
            }
            if (to != null) {
                predicates.add(criteriaBuilder.lessThanOrEqualTo(root.get("invoiceDate"), to));
            }
            String normalizedQuery = normalizeSearch(query);
            if (normalizedQuery != null) {
                String pattern = "%" + normalizedQuery + "%";
                predicates.add(criteriaBuilder.or(
                        criteriaBuilder.like(criteriaBuilder.lower(supplier.get("name")), pattern),
                        criteriaBuilder.like(criteriaBuilder.lower(root.get("invoiceNumber")), pattern),
                        criteriaBuilder.like(criteriaBuilder.lower(root.get("status")), pattern),
                        criteriaBuilder.like(criteriaBuilder.lower(root.get("notes")), pattern)));
            }
            return criteriaBuilder.and(predicates.toArray(Predicate[]::new));
        };
    }

    private Specification<SupplierPayment> supplierPaymentSpec(
            String query,
            Long supplierId,
            LocalDate from,
            LocalDate to) {
        return (root, criteriaQuery, criteriaBuilder) -> {
            List<Predicate> predicates = new ArrayList<>();
            var invoice = root.join("supplierInvoice", JoinType.LEFT);
            var supplier = invoice.join("supplier", JoinType.LEFT);
            if (supplierId != null) {
                predicates.add(criteriaBuilder.equal(supplier.get("id"), supplierId));
            }
            if (from != null) {
                predicates.add(criteriaBuilder.greaterThanOrEqualTo(root.get("paidAt"),
                        from.atStartOfDay(REPORT_ZONE).toInstant()));
            }
            if (to != null) {
                predicates.add(criteriaBuilder.lessThan(root.get("paidAt"),
                        to.plusDays(1).atStartOfDay(REPORT_ZONE).toInstant()));
            }
            String normalizedQuery = normalizeSearch(query);
            if (normalizedQuery != null) {
                String pattern = "%" + normalizedQuery + "%";
                predicates.add(criteriaBuilder.or(
                        criteriaBuilder.like(criteriaBuilder.lower(supplier.get("name")), pattern),
                        criteriaBuilder.like(criteriaBuilder.lower(invoice.get("invoiceNumber")), pattern),
                        criteriaBuilder.like(criteriaBuilder.lower(root.get("reference")), pattern),
                        criteriaBuilder.like(criteriaBuilder.lower(root.get("paymentMethod")), pattern),
                        criteriaBuilder.like(criteriaBuilder.lower(root.get("status")), pattern),
                        criteriaBuilder.like(criteriaBuilder.lower(root.get("notes")), pattern)));
            }
            return criteriaBuilder.and(predicates.toArray(Predicate[]::new));
        };
    }

    private String normalizeSearch(String query) {
        if (query == null || query.isBlank()) {
            return null;
        }
        return query.trim().toLowerCase();
    }
}
