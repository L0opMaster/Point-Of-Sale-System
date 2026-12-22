package com.kaknnea.pos.service;

import com.kaknnea.pos.domain.*;
import com.kaknnea.pos.dto.TransferDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.*;
import com.kaknnea.pos.security.StoreAccessService;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.math.BigDecimal;
import java.time.Instant;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.List;
import java.util.Optional;
import java.util.Set;
import java.util.stream.Collectors;

@Service
public class StockTransferService {
    private final StockTransferRepository stockTransferRepository;
    private final StoreRepository storeRepository;
    private final ProductRepository productRepository;
    private final StockItemRepository stockItemRepository;
    private final StockMovementRepository stockMovementRepository;
    private final StoreAccessService storeAccess;

    public StockTransferService(StockTransferRepository stockTransferRepository,
            StoreRepository storeRepository,
            ProductRepository productRepository,
            StockItemRepository stockItemRepository,
            StockMovementRepository stockMovementRepository,
            StoreAccessService storeAccess) {
        this.stockTransferRepository = stockTransferRepository;
        this.storeRepository = storeRepository;
        this.productRepository = productRepository;
        this.stockItemRepository = stockItemRepository;
        this.stockMovementRepository = stockMovementRepository;
        this.storeAccess = storeAccess;
    }

    @Transactional(readOnly = true)
    public List<TransferDtos.TransferResponse> list() {
        return list(null, false);
    }

    /**
     * {@code allStores}: every transfer, for a caller with global access only (403 otherwise; naming a store as well is a 400).
     * {@code storeId}: only transfers that touch that store - the caller must be allowed to use it. Neither: as before, every transfer
     * that touches a store the caller may use.
     */
    @Transactional(readOnly = true)
    public List<TransferDtos.TransferResponse> list(Long storeId, boolean allStores) {
        if (allStores) {
            if (storeId != null) {
                throw new ApiException("Send either storeId or allStores, not both");
            }
            if (!storeAccess.hasAllStoresAccess()) {
                throw new com.kaknnea.pos.exception.ActionForbiddenException("Only Top Management can view every store at once");
            }
            return stockTransferRepository.findTop200ByOrderByIdDesc().stream().map(this::toResponse).collect(Collectors.toList());
        }
        if (storeId != null) {
            storeAccess.requireStoreAccess(storeId);
            Set<Long> one = Set.of(storeId);
            return stockTransferRepository.findTop200ByFromStoreIdInOrToStoreIdInOrderByIdDesc(one, one).stream()
                    .map(this::toResponse).collect(Collectors.toList());
        }
        // Only transfers that touch a store the caller may use - as sender or as receiver. None -> an empty list.
        Set<Long> stores = storeAccess.permittedStoreIds();
        if (stores.isEmpty()) {
            return List.of();
        }
        return stockTransferRepository.findTop200ByFromStoreIdInOrToStoreIdInOrderByIdDesc(stores, stores).stream()
                .map(this::toResponse).collect(Collectors.toList());
    }

    @Transactional
    public TransferDtos.TransferResponse create(TransferDtos.TransferCreateRequest request) {
        if (request.getToStoreId() == null) {
            throw new ApiException("Source and destination store are required");
        }
        // A missing source falls back to the caller's single permitted store (else 400).
        request.setFromStoreId(storeAccess.resolveStoreId(request.getFromStoreId()));
        if (request.getFromStoreId().equals(request.getToStoreId())) {
            throw new ApiException("Source and destination store must be different");
        }
        if (request.getLines() == null || request.getLines().isEmpty()) {
            throw new ApiException("Add at least one transfer line");
        }
        // The SOURCE store is where the stock leaves: the caller must be authorized for it (403 before anything else is
        // read). The destination only has to exist - a warehouse may send to a branch it has no membership in.
        Store fromStore = storeAccess.requireStoreAccess(request.getFromStoreId());
        Store toStore = storeRepository.findById(request.getToStoreId())
                .orElseThrow(() -> new ApiException("To store not found"));
        StockTransfer transfer = new StockTransfer();
        transfer.setFromStore(fromStore);
        transfer.setToStore(toStore);
        transfer.setStatus("DRAFT");
        transfer.setNotes(request.getNotes());
        transfer.setLines(request.getLines().stream().map(lineReq -> {
            if (lineReq.getProductId() == null) {
                throw new ApiException("Product is required for each transfer line");
            }
            if (lineReq.getQuantity() == null || lineReq.getQuantity().compareTo(BigDecimal.ZERO) <= 0) {
                throw new ApiException("Transfer quantity must be greater than zero");
            }
            Product product = productRepository.findById(lineReq.getProductId())
                    .orElseThrow(() -> new ApiException("Product not found"));
            if (!product.isTrackInventory()) {
                throw new ApiException(product.getNameEn() + " is not inventory tracked");
            }
            // The line column holds 3 decimals and the stock row 6; a wider quantity would move more stock than the document
            // records. The unit's whole-number rule applies too.
            QuantityMath.requireStockMovementQuantity(lineReq.getQuantity(), "Transfer quantity",
                    ProductUnitRules.stockAllowsFraction(product));
            StockTransferLine line = new StockTransferLine();
            line.setTransfer(transfer);
            line.setProduct(product);
            line.setQuantity(lineReq.getQuantity());
            return line;
        }).collect(Collectors.toList()));
        StockTransfer saved = stockTransferRepository.save(transfer);
        // Assign the human-readable transfer number now that we have the DB-generated ID
        if (saved.getTransferNumber() == null) {
            saved.setTransferNumber(
                    String.format("TRF-%d-%04d", java.time.Year.now().getValue(), saved.getId()));
            saved = stockTransferRepository.save(saved);
        }
        return toResponse(saved);
    }

    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private StockBatchService stockBatchService;
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private AuditService auditService;
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private com.kaknnea.pos.repository.UserRepository userRepository;

    @Transactional
    public TransferDtos.TransferResponse complete(Long id) {
        StockTransfer transfer = lockAuthorizedTransfer(id);
        if (!"DRAFT".equals(transfer.getStatus())) {
            throw new ApiException("Transfer already completed");
        }
        Long fromStoreId = transfer.getFromStore().getId();
        Long toStoreId = transfer.getToStore().getId();
        for (StockTransferLine line : linesInLockOrder(transfer)) {
            Long productId = line.getProduct().getId();
            // Product first, then the two stock rows with the LOWER store id first: A->B and B->A on the same
            // product take the same locks in the same order, so opposite transfers cannot deadlock.
            productRepository.findByIdForUpdate(productId).orElseThrow(() -> new ApiException("Product not found"));
            Optional<StockItem> fromRow;
            Optional<StockItem> toRow;
            if (fromStoreId < toStoreId) {
                fromRow = stockItemRepository.findByProductIdAndStoreIdForUpdate(productId, fromStoreId);
                toRow = stockItemRepository.findByProductIdAndStoreIdForUpdate(productId, toStoreId);
            } else {
                toRow = stockItemRepository.findByProductIdAndStoreIdForUpdate(productId, toStoreId);
                fromRow = stockItemRepository.findByProductIdAndStoreIdForUpdate(productId, fromStoreId);
            }
            StockItem fromStock = fromRow.orElseThrow(() -> new ApiException("From store stock missing"));
            StockItem toStock = toRow
                    .orElseGet(() -> {
                        StockItem s = new StockItem();
                        s.setProduct(line.getProduct());
                        s.setStore(transfer.getToStore());
                        s.setQuantity(BigDecimal.ZERO);
                        s.setLowStockThreshold(line.getProduct().getLowStockThreshold());
                        return s;
                    });
            BigDecimal newFrom = fromStock.getQuantity().subtract(line.getQuantity());
            if (newFrom.compareTo(BigDecimal.ZERO) < 0) {
                throw new ApiException("Insufficient stock for transfer");
            }
            fromStock.setQuantity(newFrom);
            toStock.setQuantity(toStock.getQuantity().add(line.getQuantity()));
            stockItemRepository.save(fromStock);
            stockItemRepository.save(toStock);
            if (stockBatchService != null) {
                stockBatchService.transferIfTracked(
                        transfer.getFromStore(), transfer.getToStore(), line.getProduct(), line.getQuantity(),
                        "TRF-" + transfer.getId());
            }

            String actorUsername = com.kaknnea.pos.util.SecurityUtil.currentUsername();
            StockMovement out = new StockMovement();
            out.setProduct(line.getProduct());
            out.setStore(transfer.getFromStore());
            out.setMovementType("TRANSFER_OUT");
            out.setQuantity(line.getQuantity().negate());
            out.setReason(transfer.getNotes() == null || transfer.getNotes().isBlank()
                    ? "Transfer"
                    : transfer.getNotes());
            out.setCreatedBy(actorUsername);
            stockMovementRepository.save(out);

            StockMovement in = new StockMovement();
            in.setProduct(line.getProduct());
            in.setStore(transfer.getToStore());
            in.setMovementType("TRANSFER_IN");
            in.setQuantity(line.getQuantity());
            in.setReason(transfer.getNotes() == null || transfer.getNotes().isBlank()
                    ? "Transfer"
                    : transfer.getNotes());
            in.setCreatedBy(actorUsername);
            stockMovementRepository.save(in);
        }
        transfer.setStatus("COMPLETED");
        transfer.setCompletedAt(Instant.now());
        StockTransfer saved = stockTransferRepository.save(transfer);
        if (auditService != null) {
            var actor = userRepository == null ? null
                    : userRepository.findByEmail(com.kaknnea.pos.util.SecurityUtil.currentUsername()).orElse(null);
            auditService.log(actor, "STOCK_TRANSFER_COMPLETE", "StockTransfer", String.valueOf(saved.getId()),
                    "DRAFT", "COMPLETED (" + fromStoreId + "->" + toStoreId + ")");
        }
        return toResponse(saved);
    }

    @Transactional
    public TransferDtos.TransferResponse cancel(Long id) {
        StockTransfer transfer = lockAuthorizedTransfer(id);
        if (!"DRAFT".equals(transfer.getStatus())) {
            throw new ApiException("Only draft transfers can be cancelled");
        }
        transfer.setStatus("CANCELLED");
        return toResponse(stockTransferRepository.save(transfer));
    }

    /**
     * Authorize the SOURCE store, then lock the transfer, then (the caller) re-validate the status under the lock. The
     * source is read as a scalar so the transfer itself is not loaded - and cached - before the lock: the locking
     * read returns a fresh row, and a second concurrent complete / cancel waits and then sees the first one's result.
     * An unknown id is still the existing 400.
     */
    private StockTransfer lockAuthorizedTransfer(Long id) {
        Long fromStoreId = stockTransferRepository.findFromStoreIdById(id)
                .orElseThrow(() -> new ApiException("Transfer not found"));
        storeAccess.requireStoreAccess(fromStoreId);
        return stockTransferRepository.findByIdForUpdate(id)
                .orElseThrow(() -> new ApiException("Transfer not found"));
    }

    /** The lines by product id, so every transaction takes its product locks in the same order. */
    private List<StockTransferLine> linesInLockOrder(StockTransfer transfer) {
        List<StockTransferLine> lines = new ArrayList<>(transfer.getLines());
        lines.sort(Comparator.comparing(line -> line.getProduct().getId()));
        return lines;
    }

    private TransferDtos.TransferResponse toResponse(StockTransfer transfer) {
        TransferDtos.TransferResponse resp = new TransferDtos.TransferResponse();
        resp.setId(transfer.getId());
        resp.setTransferNumber(transfer.getTransferNumber());
        resp.setFromStoreId(transfer.getFromStore().getId());
        resp.setFromStoreName(transfer.getFromStore().getName());
        resp.setToStoreId(transfer.getToStore().getId());
        resp.setToStoreName(transfer.getToStore().getName());
        resp.setStatus(transfer.getStatus());
        resp.setNotes(transfer.getNotes());
        resp.setCreatedAt(transfer.getCreatedAt());
        resp.setCompletedAt(transfer.getCompletedAt());
        resp.setLines(transfer.getLines().stream().map(line -> {
            TransferDtos.TransferLineResponse lr = new TransferDtos.TransferLineResponse();
            lr.setProductId(line.getProduct().getId());
            lr.setProductNameEn(line.getProduct().getNameEn());
            lr.setStockUnitCode(
                    line.getProduct().getStockUnit() != null ? line.getProduct().getStockUnit().getCode() : "EACH");
            lr.setQuantity(line.getQuantity());
            return lr;
        }).collect(Collectors.toList()));
        return resp;
    }
}
