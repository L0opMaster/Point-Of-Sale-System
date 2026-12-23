package com.kaknnea.pos.service;

import com.kaknnea.pos.domain.Customer;
import com.kaknnea.pos.domain.DeliveryNote;
import com.kaknnea.pos.domain.DeliveryNoteLine;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.Sale;
import com.kaknnea.pos.domain.SaleLine;
import com.kaknnea.pos.domain.StockItem;
import com.kaknnea.pos.domain.StockMovement;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.dto.DeliveryNoteDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.DeliveryNoteRepository;
import com.kaknnea.pos.repository.SaleRepository;
import com.kaknnea.pos.repository.StockItemRepository;
import com.kaknnea.pos.repository.StockMovementRepository;
import com.kaknnea.pos.repository.StoreRepository;
import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.ArrayList;
import java.util.List;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import com.kaknnea.pos.util.SecurityUtil;

@Service
public class DeliveryNoteService {
    private static final List<String> ACTIVE_NOTE_STATUSES = List.of("DRAFT", "DISPATCHED");
    private static final List<String> DELIVERY_ELIGIBLE_SALE_STATUSES = List.of("DRAFT", "HOLD", "PAID", "CREDIT");

    private final DeliveryNoteRepository deliveryNoteRepository;
    private final SaleRepository saleRepository;
    private final StockItemRepository stockItemRepository;
    private final StockMovementRepository stockMovementRepository;
    private final StoreRepository storeRepository;

    public DeliveryNoteService(DeliveryNoteRepository deliveryNoteRepository,
            SaleRepository saleRepository,
            StockItemRepository stockItemRepository,
            StockMovementRepository stockMovementRepository,
            StoreRepository storeRepository) {
        this.deliveryNoteRepository = deliveryNoteRepository;
        this.saleRepository = saleRepository;
        this.stockItemRepository = stockItemRepository;
        this.stockMovementRepository = stockMovementRepository;
        this.storeRepository = storeRepository;
    }

    @Transactional(readOnly = true)
    public List<DeliveryNoteDtos.DeliveryNoteResponse> list() {
        return list(null);
    }

    /** The notes of the caller's stores (everything for an all-stores caller); {@code storeFilter} narrows to one store. A note's store is its sale's. */
    @Transactional(readOnly = true)
    public List<DeliveryNoteDtos.DeliveryNoteResponse> list(Long storeFilter) {
        if (storeScope == null) {
            return deliveryNoteRepository.findAll().stream().map(this::toResponse).toList();
        }
        StoreScopeGuard.ListScope scope = storeScope.listScope(storeFilter, "delivery notes");
        StoreScopeGuard.QueryScope qs = storeScope.queryScope(scope);
        List<DeliveryNote> rows = deliveryNoteRepository.findScoped(qs.restrict(), qs.storeIds(), qs.includeUnassigned());
        return storeScope.filterRows(scope, rows, n -> SaleStores.idOf(n.getSale())).stream().map(this::toResponse).toList();
    }

    @org.springframework.beans.factory.annotation.Autowired
    private StoreScopeGuard storeScope;

    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private com.kaknnea.pos.security.StoreAccessService storeAccess;

    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private StockBatchService stockBatchService;

    private void authorizeSaleStore(Sale sale) {
        Long saleStoreId = SaleStores.idOf(sale);
        if (storeAccess != null && saleStoreId != null) {
            storeAccess.requireStoreAccess(saleStoreId);
        }
    }

    @Transactional
    public DeliveryNoteDtos.DeliveryNoteResponse create(DeliveryNoteDtos.DeliveryNoteRequest request) {
        Sale sale = saleRepository.findById(request.getSaleId())
                .orElseThrow(() -> new ApiException("Sale not found"));
        authorizeSaleStore(sale);
        assertSaleEligible(sale);
        if (deliveryNoteRepository.existsBySaleIdAndStatusIn(sale.getId(), ACTIVE_NOTE_STATUSES)) {
            throw new ApiException("This sale already has an active delivery note");
        }
        DeliveryNote note = new DeliveryNote();
        note.setNoteNumber(nextNumber());
        note.setSale(sale);
        note.setCustomer(sale.getCustomer());
        note.setStatus("DRAFT");
        note.setDeliveryDate(LocalDate.parse(request.getDeliveryDate()));
        note.setContactName(blankToNull(request.getContactName(), sale.getCustomer()));
        note.setContactPhone(request.getContactPhone() == null || request.getContactPhone().isBlank()
                ? sale.getCustomer() != null ? sale.getCustomer().getPhone() : null
                : request.getContactPhone().trim());
        note.setDeliveryAddress(request.getDeliveryAddress() == null || request.getDeliveryAddress().isBlank() ? null : request.getDeliveryAddress().trim());
        note.setNotes(request.getNotes());
        note.setLines(new ArrayList<>());
        applyLines(note, sale, request);
        return toResponse(deliveryNoteRepository.save(note));
    }

    @Transactional
    public DeliveryNoteDtos.DeliveryNoteResponse update(Long id, DeliveryNoteDtos.DeliveryNoteRequest request) {
        DeliveryNote note = deliveryNoteRepository.findById(id)
                .orElseThrow(() -> new ApiException("Delivery note not found"));
        if (!"DRAFT".equalsIgnoreCase(note.getStatus())) {
            throw new ApiException("Only draft delivery notes can be edited");
        }
        if (!note.getSale().getId().equals(request.getSaleId())) {
            throw new ApiException("Delivery note sale cannot be changed");
        }
        Sale sale = saleRepository.findById(request.getSaleId())
                .orElseThrow(() -> new ApiException("Sale not found"));
        authorizeSaleStore(sale);
        assertSaleEligible(sale);
        if (deliveryNoteRepository.existsBySaleIdAndStatusInAndIdNot(sale.getId(), ACTIVE_NOTE_STATUSES, note.getId())) {
            throw new ApiException("This sale already has an active delivery note");
        }
        note.setSale(sale);
        note.setCustomer(sale.getCustomer());
        note.setDeliveryDate(LocalDate.parse(request.getDeliveryDate()));
        note.setContactName(blankToNull(request.getContactName(), sale.getCustomer()));
        note.setContactPhone(request.getContactPhone() == null || request.getContactPhone().isBlank()
                ? sale.getCustomer() != null ? sale.getCustomer().getPhone() : null
                : request.getContactPhone().trim());
        note.setDeliveryAddress(request.getDeliveryAddress() == null || request.getDeliveryAddress().isBlank() ? null : request.getDeliveryAddress().trim());
        note.setNotes(request.getNotes());
        note.getLines().clear();
        applyLines(note, sale, request);
        return toResponse(deliveryNoteRepository.save(note));
    }

    /**
     * Moves a note to {@code status}. Marking a note DELIVERED is the one transition that moves stock, so it takes the
     * sale row lock FIRST (the order refund, void and payment use for a sale) and then the note row lock, and only after
     * both are held re-reads the note's status and re-checks the sale. Two requests for the same note therefore take
     * turns, and the second one finds the note already DELIVERED.
     *
     * <p>A repeated DELIVERED request on a note that is already DELIVERED is a safe no-op: it returns the note unchanged
     * and moves no stock, so a client that retries after a lost response gets the same answer instead of an error.
     * The other transitions never touch stock and lock only the note.
     */
    @Transactional
    public DeliveryNoteDtos.DeliveryNoteResponse updateStatus(Long id, String status) {
        String normalized = status == null ? "" : status.trim().toUpperCase();
        if (!List.of("DRAFT", "DISPATCHED", "DELIVERED", "CANCELLED").contains(normalized)) {
            throw new ApiException("Unsupported delivery note status");
        }
        // Unlocked read, only to learn which sale to lock; the status that is judged is the one read under the locks.
        DeliveryNote unlocked = deliveryNoteRepository.findById(id).orElseThrow(() -> new ApiException("Delivery note not found"));
        boolean delivering = "DELIVERED".equals(normalized);
        Sale sale = null;
        if (delivering) {
            sale = saleRepository.findByIdForUpdate(unlocked.getSale().getId())
                    .orElseThrow(() -> new ApiException("Sale not found"));
            authorizeSaleStore(sale);
        } else {
            authorizeSaleStore(unlocked.getSale());
        }
        DeliveryNote note = deliveryNoteRepository.findByIdForUpdate(id).orElseThrow(() -> new ApiException("Delivery note not found"));
        if (delivering && "DELIVERED".equals(note.getStatus())) {
            return toResponse(note);
        }
        assertStatusTransitionAllowed(note.getStatus(), normalized);
        if (delivering) {
            assertSaleStillEligibleForDelivery(sale);
            applyDelivery(note);
        }
        note.setStatus(normalized);
        return toResponse(deliveryNoteRepository.save(note));
    }

    /** Per-counter delivery note numbers (optional so hand-built unit-test instances keep working). */
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private DocumentNumberService documentNumbers;

    private String nextNumber() {
        if (documentNumbers != null) {
            return documentNumbers.nextDeliveryNoteNumber();
        }
        long next = deliveryNoteRepository.findTopByOrderByIdDesc()
                .map(existing -> existing.getId() + 1)
                .orElse(1L);
        return "DN-" + String.format("%05d", next);
    }

    private String blankToNull(String value, Customer customer) {
        if (value != null && !value.isBlank()) {
            return value.trim();
        }
        return customer != null ? customer.getNameEn() : null;
    }

    private void applyLines(DeliveryNote note, Sale sale, DeliveryNoteDtos.DeliveryNoteRequest request) {
        List<DeliveryNoteDtos.DeliveryNoteLineRequest> lineRequests = request.getLines() == null || request.getLines().isEmpty()
                ? sale.getLines().stream().map(line -> {
                    DeliveryNoteDtos.DeliveryNoteLineRequest lr = new DeliveryNoteDtos.DeliveryNoteLineRequest();
                    lr.setSaleLineId(line.getId());
                    lr.setQuantity(line.getQuantity());
                    return lr;
                }).toList()
                : request.getLines();

        for (DeliveryNoteDtos.DeliveryNoteLineRequest lineRequest : lineRequests) {
            SaleLine saleLine = sale.getLines().stream()
                    .filter(line -> line.getId().equals(lineRequest.getSaleLineId()))
                    .findFirst()
                    .orElseThrow(() -> new ApiException("Sale line not found"));
            BigDecimal remainingDeliveryQty = saleLine.getQuantity().subtract(safeQuantity(saleLine.getDeliveredQuantity()));
            if (lineRequest.getQuantity().compareTo(BigDecimal.ZERO) <= 0
                    || lineRequest.getQuantity().compareTo(remainingDeliveryQty) > 0) {
                throw new ApiException("Invalid delivery quantity for " + saleLine.getProduct().getNameEn());
            }
            DeliveryNoteLine line = new DeliveryNoteLine();
            line.setDeliveryNote(note);
            line.setSaleLine(saleLine);
            line.setQuantity(lineRequest.getQuantity());
            note.getLines().add(line);
        }
    }

    private void assertSaleEligible(Sale sale) {
        String status = sale.getStatus() == null ? "" : sale.getStatus().trim().toUpperCase();
        if (!DELIVERY_ELIGIBLE_SALE_STATUSES.contains(status)) {
            throw new ApiException("Sale is not eligible for delivery note creation");
        }
    }

    /** The same status rule as note creation, applied again at delivery time on the locked sale: a note created while the sale was open must not deliver after the sale was voided or refunded. */
    private void assertSaleStillEligibleForDelivery(Sale sale) {
        String status = sale.getStatus() == null ? "" : sale.getStatus().trim().toUpperCase();
        if (!DELIVERY_ELIGIBLE_SALE_STATUSES.contains(status)) {
            throw new ApiException("This delivery note cannot be delivered: its sale is no longer eligible for delivery (status "
                    + status + ")");
        }
    }

    private void assertStatusTransitionAllowed(String currentStatus, String nextStatus) {
        String current = currentStatus == null ? "" : currentStatus.trim().toUpperCase();
        if (current.equals(nextStatus)) {
            return;
        }
        if ("DELIVERED".equals(current) || "CANCELLED".equals(current)) {
            throw new ApiException("Delivery note is already finalized");
        }
        if ("DRAFT".equals(current) && !List.of("DISPATCHED", "CANCELLED").contains(nextStatus)) {
            throw new ApiException("Draft delivery notes can only be dispatched or cancelled");
        }
        if ("DISPATCHED".equals(current) && !List.of("DELIVERED", "CANCELLED").contains(nextStatus)) {
            throw new ApiException("Dispatched delivery notes can only be delivered or cancelled");
        }
    }

    private void applyDelivery(DeliveryNote note) {
        Sale sale = note.getSale();
        // Pass 1 writes nothing. It checks every line's quantity and, if this delivery will move tracked stock, resolves
        // the store ONCE with the strict rule, so a bad quantity or an ambiguous store refuses the whole delivery before
        // the first counter, stock row or movement changes.
        Store store = null;
        for (DeliveryNoteLine noteLine : note.getLines()) {
            SaleLine saleLine = noteLine.getSaleLine();
            BigDecimal deliveredQty = noteLine.getQuantity();
            BigDecimal remainingDeliveryQty = saleLine.getQuantity().subtract(safeQuantity(saleLine.getDeliveredQuantity()));
            if (deliveredQty.compareTo(remainingDeliveryQty) > 0) {
                throw new ApiException("Delivery quantity exceeds remaining undelivered quantity for "
                        + saleLine.getProduct().getNameEn());
            }
            BigDecimal remainingStockQty = saleLine.getQuantity().subtract(safeQuantity(saleLine.getStockDeductedQuantity()));
            if (store == null && deliveredQty.min(remainingStockQty).compareTo(BigDecimal.ZERO) > 0
                    && movesTrackedStock(saleLine.getProduct())) {
                store = InventoryStoreResolver.resolve(sale, null, storeRepository);
            }
        }
        List<DeliveryNoteLine> sortedLines = new ArrayList<>(note.getLines());
        sortedLines.sort(java.util.Comparator.comparing(nl -> nl.getSaleLine().getProduct().getId()));
        for (DeliveryNoteLine noteLine : sortedLines) {
            SaleLine saleLine = noteLine.getSaleLine();
            BigDecimal deliveredQty = noteLine.getQuantity();
            BigDecimal remainingDeliveryQty = saleLine.getQuantity().subtract(safeQuantity(saleLine.getDeliveredQuantity()));
            if (deliveredQty.compareTo(remainingDeliveryQty) > 0) {
                throw new ApiException("Delivery quantity exceeds remaining undelivered quantity for "
                        + saleLine.getProduct().getNameEn());
            }
            BigDecimal remainingStockQty = saleLine.getQuantity().subtract(safeQuantity(saleLine.getStockDeductedQuantity()));
            BigDecimal stockQtyToDeduct = deliveredQty.min(remainingStockQty);
            if (stockQtyToDeduct.compareTo(BigDecimal.ZERO) > 0) {
                SaleService.applyLineCostSnapshot(saleLine, stockQtyToDeduct);
                applyStockForDelivery(sale, saleLine.getProduct(), stockQtyToDeduct, note.getNoteNumber(), store);
                saleLine.setStockDeductedQuantity(safeQuantity(saleLine.getStockDeductedQuantity()).add(stockQtyToDeduct));
            }
            saleLine.setDeliveredQuantity(safeQuantity(saleLine.getDeliveredQuantity()).add(deliveredQty));
        }
        sale.setStockApplied(sale.getLines().stream()
                .allMatch(line -> line.getQuantity().subtract(safeQuantity(line.getStockDeductedQuantity()))
                        .compareTo(BigDecimal.ZERO) <= 0));
    }

    private void applyStockForDelivery(Sale sale, Product product, BigDecimal quantity, String noteNumber, Store store) {
        if (isAssembledBundle(product)) {
            for (var component : product.getBundleComponents()) {
                applyTrackedStockDeduction(sale,
                        component.getComponentProduct(),
                        quantity.multiply(component.getComponentQuantity()),
                        noteNumber,
                        product.getNameEn(),
                        store);
            }
            return;
        }
        applyTrackedStockDeduction(sale, product, quantity, noteNumber, null, store);
    }

    /** True when delivering this product moves stock: a tracked product, or an assembled bundle with a tracked component. */
    private boolean movesTrackedStock(Product product) {
        if (isAssembledBundle(product)) {
            return product.getBundleComponents().stream().anyMatch(c -> c.getComponentProduct().isTrackInventory());
        }
        return product.isTrackInventory();
    }

    /**
     * {@code store} was resolved once, strictly, by {@link #applyDelivery} before any write; it is never looked up here,
     * so a delivery cannot land in "the first store". NOTE (Phase 64C, not done here): the quantity is still deducted in
     * raw sale units without unit conversion, and the stock row is read without a row lock.
     */
    private void applyTrackedStockDeduction(Sale sale, Product product, BigDecimal quantity, String noteNumber,
            String sourceProductName, Store store) {
        if (!product.isTrackInventory()) {
            return;
        }
        StockItem item = stockItemRepository.findByProductIdAndStoreIdForUpdate(product.getId(), store.getId())
                .orElseGet(() -> {
                    StockItem stockItem = new StockItem();
                    stockItem.setProduct(product);
                    stockItem.setStore(store);
                    stockItem.setQuantity(BigDecimal.ZERO);
                    stockItem.setLowStockThreshold(product.getLowStockThreshold());
                    return stockItemRepository.save(stockItem);
                });
        BigDecimal stockQuantity = ProductUnitRules.toExactStockUnitQuantity(
                product, quantity, (product.getNameEn() != null ? product.getNameEn() : "Product") + " stock quantity");
        BigDecimal nextQty = item.getQuantity().subtract(stockQuantity);
        if (nextQty.compareTo(BigDecimal.ZERO) < 0) {
            throw new ApiException("Insufficient stock for product " + product.getNameEn());
        }
        item.setQuantity(nextQty);
        stockItemRepository.save(item);
        if (stockBatchService != null) {
            stockBatchService.deductFefo(store, product, stockQuantity, com.kaknnea.pos.util.BusinessTime.today());
        }

        StockMovement movement = new StockMovement();
        movement.setProduct(product);
        movement.setStore(store);
        movement.setMovementType("SALE");
        movement.setQuantity(stockQuantity.negate());
        String reason = "Delivery posted";
        if (sourceProductName != null && !sourceProductName.isBlank()) {
            reason += " - " + sourceProductName;
        }
        movement.setReason(reason + " [" + noteNumber + "]");
        movement.setCreatedBy(SecurityUtil.currentUsername());
        stockMovementRepository.save(movement);
    }

    private boolean isAssembledBundle(Product product) {
        return "BUNDLE".equals(product.getProductType()) && "ASSEMBLED_ON_SALE".equals(product.getBundleMode());
    }

    private BigDecimal safeQuantity(BigDecimal value) {
        return value == null ? BigDecimal.ZERO : value;
    }

    private DeliveryNoteDtos.DeliveryNoteResponse toResponse(DeliveryNote note) {
        DeliveryNoteDtos.DeliveryNoteResponse response = new DeliveryNoteDtos.DeliveryNoteResponse();
        response.setId(note.getId());
        response.setNoteNumber(note.getNoteNumber());
        response.setSaleId(note.getSale().getId());
        response.setSaleNumber(note.getSale().getSaleNumber());
        response.setCustomerId(note.getCustomer() != null ? note.getCustomer().getId() : null);
        response.setCustomerName(note.getCustomer() != null ? note.getCustomer().getNameEn() : "Walk-in");
        response.setStatus(note.getStatus());
        response.setDeliveryDate(note.getDeliveryDate().toString());
        response.setContactName(note.getContactName());
        response.setContactPhone(note.getContactPhone());
        response.setDeliveryAddress(note.getDeliveryAddress());
        response.setNotes(note.getNotes());
        response.setLines(note.getLines().stream().map(line -> {
            DeliveryNoteDtos.DeliveryNoteLineResponse lr = new DeliveryNoteDtos.DeliveryNoteLineResponse();
            lr.setId(line.getId());
            lr.setSaleLineId(line.getSaleLine().getId());
            lr.setProductId(line.getSaleLine().getProduct().getId());
            lr.setProductNameEn(line.getSaleLine().getProduct().getNameEn());
            lr.setQuantity(line.getQuantity());
            return lr;
        }).toList());
        return response;
    }
}
