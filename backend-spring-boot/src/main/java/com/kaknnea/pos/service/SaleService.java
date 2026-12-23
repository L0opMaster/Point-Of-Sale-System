package com.kaknnea.pos.service;

import java.math.BigDecimal;
import com.kaknnea.pos.util.BusinessTime;
import java.math.RoundingMode;
import java.time.Instant;
import java.time.LocalDate;
import java.time.LocalTime;
import java.time.ZoneId;
import java.time.temporal.ChronoUnit;
import java.text.Normalizer;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Objects;
import java.util.stream.Collectors;

import org.springframework.data.domain.PageRequest;
import org.springframework.data.domain.Pageable;
import org.springframework.data.domain.Sort;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.security.crypto.password.PasswordEncoder;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.kaknnea.pos.domain.*;
import com.kaknnea.pos.dto.DiningSessionDtos;
import com.kaknnea.pos.dto.OfflineSyncDtos;
import com.kaknnea.pos.dto.SaleDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.*;
import com.kaknnea.pos.domain.CustomerCreditAllocation;
import com.kaknnea.pos.domain.SaleCreditReturn;
import com.kaknnea.pos.repository.SaleCreditReturnRepository;
import com.kaknnea.pos.util.DocumentNumberUtil;
import com.kaknnea.pos.util.SecurityUtil;
import com.kaknnea.pos.util.TaxCalculator;
// import com.kaknnea.pos.service.AuditService;
// import com.kaknnea.pos.service.PdfService;

@Service
public class SaleService {
    private static final Logger log = LoggerFactory.getLogger(SaleService.class);
    private static final BigDecimal REFUND_APPROVAL_THRESHOLD = new BigDecimal("50.00");
    private static final ObjectMapper MODIFIER_MAPPER = new ObjectMapper();

    private final SaleRepository saleRepository;
    private final ProductRepository productRepository;
    private final StockItemRepository stockItemRepository;
    private final StockMovementRepository stockMovementRepository;
    private final PaymentRepository paymentRepository;
    private final SaleDiscountRepository saleDiscountRepository;
    private final CustomerRepository customerRepository;
    private final CustomerCreditAccountRepository creditAccountRepository;
    private final ShiftRepository shiftRepository;
    private final BusinessSettingsRepository businessSettingsRepository;
    private final TableRepository tableRepository;
    private final PdfService pdfService;
    private final AuditService auditService;
    private final CashEventService cashEventService;
    private final UserRepository userRepository;
    private final StoreRepository storeRepository;
    private final PasswordEncoder passwordEncoder;

    /** Roles-release policy collaborators. Optional on purpose: hand-built instances (unit tests) run without a policy. */
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private PolicyGate policyGate;
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private SecurityPolicyService securityPolicy;
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private ApprovalService approvalService;
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private com.kaknnea.pos.security.StoreAccessService storeAccess;
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private StoreScopeGuard storeScope;
    /** Per-store settings (company value unless the store overrides it). Optional so hand-built unit-test instances keep working. */
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private SettingsResolver settingsResolver;
    /** Per-store document numbers (optional so hand-built unit-test instances keep working). */
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private DocumentNumberService documentNumbers;
    /** Optional transaction manager for clean REQUIRES_NEW recovery on idempotency races & approver lockouts. */
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private org.springframework.transaction.PlatformTransactionManager transactionManager;
    /** Optional store-membership lookup for inline manager refund approval store checks. */
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private com.kaknnea.pos.repository.UserStoreRepository userStoreRepository;
    private final PriceListService priceListService;
    private final CreditCollectionService creditCollectionService;
    private final CustomerCreditAllocationRepository creditAllocationRepository;

    /** Dated credit-return events (see {@link SaleCreditReturn}); field-injected so the long constructor stays as it is. */
    @org.springframework.beans.factory.annotation.Autowired
    private SaleCreditReturnRepository creditReturnRepository;
    private final EmailService emailService;
    private final CurrencySettingRepository currencySettingRepository;
    private final DiningSessionService diningSessionService;
    private final QrOrderBroadcastService broadcastService;
    private final KitchenTicketService kitchenTicketService;
    private final OrderAuditLogService orderAuditLogService;
    private final LoyaltyService loyaltyService;

    public SaleService(SaleRepository saleRepository,
            ProductRepository productRepository,
            StockItemRepository stockItemRepository,
            StockMovementRepository stockMovementRepository,
            PaymentRepository paymentRepository,
            SaleDiscountRepository saleDiscountRepository,
            CustomerRepository customerRepository,
            CustomerCreditAccountRepository creditAccountRepository,
            ShiftRepository shiftRepository,
            BusinessSettingsRepository businessSettingsRepository,
            TableRepository tableRepository,
            PdfService pdfService,
            AuditService auditService,
            CashEventService cashEventService,
            UserRepository userRepository,
            StoreRepository storeRepository,
            PasswordEncoder passwordEncoder,
            PriceListService priceListService,
            CreditCollectionService creditCollectionService,
            CustomerCreditAllocationRepository creditAllocationRepository,
            EmailService emailService,
            CurrencySettingRepository currencySettingRepository,
            DiningSessionService diningSessionService,
            QrOrderBroadcastService broadcastService,
            KitchenTicketService kitchenTicketService,
            OrderAuditLogService orderAuditLogService,
            LoyaltyService loyaltyService) {
        this.saleRepository = saleRepository;
        this.productRepository = productRepository;
        this.stockItemRepository = stockItemRepository;
        this.stockMovementRepository = stockMovementRepository;
        this.paymentRepository = paymentRepository;
        this.saleDiscountRepository = saleDiscountRepository;
        this.customerRepository = customerRepository;
        this.creditAccountRepository = creditAccountRepository;
        this.shiftRepository = shiftRepository;
        this.businessSettingsRepository = businessSettingsRepository;
        this.tableRepository = tableRepository;
        this.pdfService = pdfService;
        this.auditService = auditService;
        this.cashEventService = cashEventService;
        this.userRepository = userRepository;
        this.storeRepository = storeRepository;
        this.passwordEncoder = passwordEncoder;
        this.priceListService = priceListService;
        this.creditCollectionService = creditCollectionService;
        this.creditAllocationRepository = creditAllocationRepository;
        this.emailService = emailService;
        this.currencySettingRepository = currencySettingRepository;
        this.diningSessionService = diningSessionService;
        this.broadcastService = broadcastService;
        this.kitchenTicketService = kitchenTicketService;
        this.orderAuditLogService = orderAuditLogService;
        this.loyaltyService = loyaltyService;
    }

    /** The KHR-per-USD rate currently configured in Settings, or null if KHR isn't set up. */
    private BigDecimal currentKhrExchangeRate() {
        return com.kaknnea.pos.util.ExchangeRateUtil.currentKhrRate(currencySettingRepository);
    }

    // All methods (create, update, hold, resume, voidSale, pay, credit, refund,
    // repayCreditSale, receipt, invoicePdf, listByStatus, listByShift) are already
    // implemented below and inside this class.
    // ...existing methods...

    // Tax (which rate applies, per-line amounts, rounding) lives in
    // com.kaknnea.pos.util.TaxCalculator, shared with HeldTicketService and
    // QrOrderService — see that class's doc comment.

    public SaleDtos.SaleResponse create(SaleDtos.SaleCreateRequest request) {
        String effectiveClientRef = trimToNull(request.getClientRef());
        if (effectiveClientRef == null) {
            effectiveClientRef = trimToNull(request.getIdempotencyKey());
        }
        try {
            if (transactionManager != null) {
                var tx = new org.springframework.transaction.support.TransactionTemplate(transactionManager);
                return tx.execute(status -> createInTx(request));
            }
            return createInTx(request);
        } catch (org.springframework.dao.DataIntegrityViolationException ex) {
            if (effectiveClientRef != null) {
                SaleDtos.SaleResponse raced = findRacedSaleResponseInNewTx(effectiveClientRef);
                if (raced != null) {
                    return raced;
                }
            }
            throw ex;
        }
    }

    private SaleDtos.SaleResponse findRacedSaleResponseInNewTx(String clientRef) {
        if (transactionManager != null) {
            var tx = new org.springframework.transaction.support.TransactionTemplate(transactionManager);
            tx.setPropagationBehavior(org.springframework.transaction.TransactionDefinition.PROPAGATION_REQUIRES_NEW);
            tx.setReadOnly(true);
            return tx.execute(status -> saleRepository.findByClientRef(clientRef).map(this::toResponse).orElse(null));
        }
        return saleRepository.findByClientRef(clientRef).map(this::toResponse).orElse(null);
    }

    private SaleDtos.SaleResponse createInTx(SaleDtos.SaleCreateRequest request) {
        String effectiveClientRef = trimToNull(request.getClientRef());
        if (effectiveClientRef == null) {
            effectiveClientRef = trimToNull(request.getIdempotencyKey());
        }
        if (effectiveClientRef != null) {
            Sale existing = saleRepository.findByClientRef(effectiveClientRef).orElse(null);
            if (existing != null) {
                return toResponse(existing);
            }
        }
        requireValidSaleLineQuantities(request); // input-only: before the table, the sale or any line is touched

        Sale sale = new Sale();
        sale.setStatus("DRAFT");
        sale.setClientRef(effectiveClientRef);
        sale.setDisplayName(trimToNull(request.getDisplayName()));

        // Set store first (table -> request storeId -> single permitted store / device store) so multi-store Easy Mode
        // immediately resolves both the sale's store and the actor's store-matching shift.
        User actor = userRepository.findByEmail(SecurityUtil.currentUsername()).orElseThrow();
        sale.setCreatedBy(actor);
        sale.setTerminalId(request.getTerminalId());
        if (request.getTableId() != null) {
            RestaurantTable saleTable = tableRepository.findById(request.getTableId()).orElse(null);
            sale.setTable(saleTable);
            if (saleTable != null && saleTable.getStore() != null) {
                sale.setStore(saleTable.getStore()); // a ticket on a table belongs to the table's store
            }
            if (saleTable != null) {
                // Joins the table's already-open dining session if one
                // exists (e.g. this direct sale is what finalizes a table
                // that already has held-ticket/QR orders on it), opens a
                // new one otherwise.
                sale.setDiningSession(diningSessionService.getOrOpenActiveSession(saleTable, actor));
                // Mirrors HeldTicketService#markTableOccupied — this direct-
                // create path can also seat a table's first order (e.g. a
                // dine-in sale created without ever going through Hold), so
                // it must flip the table's status the same way or the table
                // picker keeps showing it AVAILABLE while this sale silently
                // occupies it for HeldTicketService#assertTableAvailable's
                // purposes — the "table shows available, Hold fails" bug.
                if ("AVAILABLE".equals(saleTable.getStatus())) {
                    saleTable.setStatus("OCCUPIED");
                    tableRepository.save(saleTable);
                }
            }
        }
        assignStoreIfMissing(sale, request.getStoreId());
        // The shift the ticket was CREATED on (informational; the paying shift is resolved at payment time).
        sale.setShift(ShiftResolver.resolveReceivingShift(
                shiftRepository, actor, sale.getStore() != null ? sale.getStore().getId() : null, false));
        assignStoreIfMissing(sale, request.getStoreId());

        if (request.getCustomerId() != null) {
            sale.setCustomer(customerRepository.findById(request.getCustomerId()).orElse(null));
        }

        sale.setOrderDate(parseDateOrDefault(request.getOrderDate(), BusinessTime.today()));
        sale.setDeliveryDate(parseDate(request.getDeliveryDate()));
        sale.setPaymentTerms(resolvePaymentTerms(request.getPaymentTerms(), sale.getCustomer()));
        sale.setDeliveryCharge(safeAmount(request.getDeliveryCharge()));
        sale.setOtherCharge(safeAmount(request.getOtherCharge()));
        sale.setDepositAmount(safeAmount(request.getDepositAmount()));

        // Read once per sale: every line is stamped with, and the sale freezes,
        // the Global Tax switch as it is right now.
        final TaxCalculator.TaxContext taxContext = TaxCalculator.TaxContext.resolve(businessSettingsRepository);
        List<SaleLine> lines = request.getLines().stream().map(lineReq -> {
            Product product = productRepository.findById(lineReq.getProductId())
                .orElseThrow(() -> new ApiException("Product not found"));
            QuantityMath.requireUnitQuantity(lineReq.getQuantity(), "Line quantity", ProductUnitRules.saleAllowsFraction(product));
            BigDecimal unitPrice = resolveUnitPriceWithModifiers(lineReq, product, sale.getCustomer());
            SaleLine line = new SaleLine();
            line.setSale(sale);
            line.setProduct(product);
            line.setQuantity(lineReq.getQuantity());
            line.setUnitPrice(unitPrice);
            line.setLineDiscount(lineReq.getLineDiscount() == null ? BigDecimal.ZERO : lineReq.getLineDiscount());
            TaxCalculator.stampFromProduct(line, product, taxContext);
            line.setLineNote(lineReq.getNote());
            line.setModifierSummary(lineReq.getModifierSummary());
            line.setModifierData(lineReq.getModifierData());
            BigDecimal lineTotal = unitPrice.multiply(lineReq.getQuantity())
                .subtract(line.getLineDiscount());
            line.setLineTotal(lineTotal);
            return line;
        }).collect(Collectors.toList());
        sale.getLines().clear();
        sale.getLines().addAll(lines);
        validateSaleStockAvailable(sale, false, null); // draft/edit: read-only check, store may not be known yet

        enforcePricingPolicy(request, sale);
        BigDecimal subtotal = lines.stream().map(SaleLine::getLineTotal).reduce(BigDecimal.ZERO, BigDecimal::add);
        sale.setSubtotal(subtotal);
        BigDecimal rewardDiscount = loyaltyService.applyReward(sale, request.getRedeemedRewardId());
        enforceRewardDiscount(request.getApprovalTokens(), sale, rewardDiscount, subtotal);
        BigDecimal discount = (request.getInvoiceDiscount() == null ? BigDecimal.ZERO : request.getInvoiceDiscount())
                .add(rewardDiscount);
        BigDecimal taxable = subtotal.subtract(discount);
        // request.getTaxRate() is vestigial — tax is per-product now (see
        // TaxCalculator); a stale client still sending it is harmless.
        BigDecimal taxAmount = TaxCalculator.applyLineTaxes(lines, discount, taxContext.inclusive());
        BigDecimal grandTotal = (taxContext.inclusive() ? taxable : taxable.add(taxAmount))
                .add(sale.getDeliveryCharge()).add(sale.getOtherCharge());
        sale.setDiscountAmount(discount);
        sale.setTaxRate(TaxCalculator.blendedTaxRate(taxable, taxAmount));
        sale.setTaxAmount(taxAmount);
        sale.setGlobalTaxEnabled(taxContext.mode() != TaxCalculator.TaxMode.NONE);
        sale.setTaxMode(taxContext.mode().name());
        sale.setGrandTotal(grandTotal);
        sale.setTotalAmount(grandTotal);
        sale.setPaidAmount(BigDecimal.ZERO);
        sale.setChangeAmount(BigDecimal.ZERO);
        sale.setNote(request.getNote());
        sale.setOrderMode(request.getOrderMode());
        sale.setDeliveryRecipientName(request.getDeliveryRecipientName());
        sale.setDeliveryPhone(request.getDeliveryPhone());
        sale.setDeliveryAddress(request.getDeliveryAddress());
        sale.setDeliveryLandmark(request.getDeliveryLandmark());
        sale.setDeliveryNote(request.getDeliveryNote());
        sale.setExchangeRateKhr(currentKhrExchangeRate());

        Sale saved = saleRepository.saveAndFlush(sale);
        persistInvoiceDiscount(saved, discount, request.getDiscountReason());
        orderAuditLogService.record(saved, saved.getDiningSession(), actor, OrderAuditLogService.SOURCE_POS_APP);
        return toResponse(saved);
    }

    /**
     * Replays an offline-completed POS checkout in a single idempotent transaction (V223):
     * deduplicates by {@code clientRef}, avoids mutating closed Z-report shifts, deducts stock allowing
     * flagged negative variances so already-paid revenue is never lost, and records offline audit fields.
     */
    public OfflineSyncDtos.OfflineSaleSyncResponse syncOfflineSale(OfflineSyncDtos.OfflineSaleSyncRequest request) {
        String effectiveClientRef = trimToNull(request.getClientRef());
        if (effectiveClientRef == null) {
            throw new ApiException("clientRef is required for offline sale sync");
        }
        try {
            if (transactionManager != null) {
                var tx = new org.springframework.transaction.support.TransactionTemplate(transactionManager);
                return tx.execute(status -> syncOfflineSaleInTx(request, effectiveClientRef));
            }
            return syncOfflineSaleInTx(request, effectiveClientRef);
        } catch (org.springframework.dao.DataIntegrityViolationException ex) {
            OfflineSyncDtos.OfflineSaleSyncResponse raced = findRacedOfflineResponseInNewTx(effectiveClientRef);
            if (raced != null) {
                return raced;
            }
            throw ex;
        }
    }

    private OfflineSyncDtos.OfflineSaleSyncResponse findRacedOfflineResponseInNewTx(String clientRef) {
        if (transactionManager != null) {
            var tx = new org.springframework.transaction.support.TransactionTemplate(transactionManager);
            tx.setPropagationBehavior(org.springframework.transaction.TransactionDefinition.PROPAGATION_REQUIRES_NEW);
            tx.setReadOnly(true);
            return tx.execute(status -> saleRepository.findByClientRef(clientRef).map(this::deduplicatedOfflineResponse).orElse(null));
        }
        return saleRepository.findByClientRef(clientRef).map(this::deduplicatedOfflineResponse).orElse(null);
    }

    private OfflineSyncDtos.OfflineSaleSyncResponse syncOfflineSaleInTx(OfflineSyncDtos.OfflineSaleSyncRequest request, String effectiveClientRef) {
        Sale existing = saleRepository.findByClientRef(effectiveClientRef).orElse(null);
        Sale orphanedDraft = null;
        if (existing != null) {
            if (isFinanciallyCompleted(existing) || existing.isSyncedFromOffline()) {
                return deduplicatedOfflineResponse(existing);
            }
            boolean isOrphanedDraft = "DRAFT".equalsIgnoreCase(existing.getStatus())
                    && existing.getTable() == null
                    && existing.getPayments().isEmpty()
                    && !hasStockOrDeliveryHistory(existing.getLines());
            if (!isOrphanedDraft) {
                throw new ApiException("OFFLINE_CLIENT_REF_CONFLICT: existing sale #"
                        + existing.getId() + " has status " + existing.getStatus());
            }
            orphanedDraft = existing;
        }
        if (request.getLines() == null || request.getLines().isEmpty()) {
            throw new ApiException("Offline sale must contain at least one line item");
        }
        int lineNum = 0;
        for (SaleDtos.SaleLineRequest lineReq : request.getLines()) {
            lineNum++;
            QuantityMath.requireEntryQuantity(lineReq.getQuantity(), "Line " + lineNum + " quantity", true, null);
        }

        User actor = userRepository.findByEmail(SecurityUtil.currentUsername()).orElseThrow();
        List<String> warnings = new ArrayList<>();
        String offlineCashier = trimToNull(request.getOfflineCashierEmail());
        boolean diffOfflineCashier = offlineCashier != null && actor.getEmail() != null
                && !offlineCashier.equalsIgnoreCase(actor.getEmail());
        if (diffOfflineCashier) {
            warnings.add("OFFLINE_CASHIER:" + offlineCashier);
        }

        Sale sale = orphanedDraft != null ? orphanedDraft : new Sale();
        if (orphanedDraft != null) {
            sale.getDiscounts().clear();
            sale.setCustomer(null);
        }
        sale.setClientRef(effectiveClientRef);
        sale.setOfflineReceiptRef(trimToNull(request.getOfflineReceiptRef()));
        sale.setSyncedFromOffline(true);
        Instant clientCreated = parseOfflineInstant(request.getClientCreatedAt());
        sale.setClientCreatedAt(clientCreated);
        sale.setDisplayName(trimToNull(request.getDisplayName()));
        sale.setCreatedBy(actor);
        sale.setTerminalId(trimToNull(request.getTerminalId()));
        assignStoreIfMissing(sale, request.getStoreId());

        if (request.getCustomerId() != null) {
            sale.setCustomer(customerRepository.findById(request.getCustomerId()).orElse(null));
        }

        Shift paymentShift = resolveShiftForOfflineSync(actor, request.getShiftId(), sale, warnings);
        sale.setShift(paymentShift);
        assignStoreIfMissing(sale, request.getStoreId());

        sale.setOrderDate(clientCreated != null ? BusinessTime.dateOf(clientCreated) : BusinessTime.today());
        sale.setDeliveryCharge(BigDecimal.ZERO);
        sale.setOtherCharge(BigDecimal.ZERO);
        sale.setDepositAmount(BigDecimal.ZERO);

        final TaxCalculator.TaxContext taxContext = TaxCalculator.TaxContext.resolve(businessSettingsRepository);
        List<SaleLine> lines = request.getLines().stream().map(lineReq -> {
            Product product = productRepository.findById(lineReq.getProductId())
                    .orElseThrow(() -> new ApiException("Product not found: " + lineReq.getProductId()));
            QuantityMath.requireUnitQuantity(lineReq.getQuantity(), "Line quantity", ProductUnitRules.saleAllowsFraction(product));
            BigDecimal catalogUnit = catalogPriceOrZero(lineReq, product, sale.getCustomer())
                    .add(modifierPriceDelta(product, lineReq.getModifierData(), false));
            BigDecimal requestedUnit = lineReq.getUnitPrice() != null ? lineReq.getUnitPrice().max(BigDecimal.ZERO) : null;
            BigDecimal unitPrice = requestedUnit != null ? requestedUnit : catalogUnit;
            if (requestedUnit != null && requestedUnit.compareTo(catalogUnit) != 0) {
                boolean actorCanOverride = com.kaknnea.pos.util.RoleUtil.hasRole("OWNER")
                        || ShiftPermissions.callerHoldsAny(PosPermissions.PRICE_OVERRIDE);
                if (diffOfflineCashier || !actorCanOverride) {
                    String sku = product.getSku() != null ? product.getSku() : String.valueOf(product.getId());
                    warnings.add("OFFLINE_PRICE_DIFF:" + sku);
                }
            }
            SaleLine line = new SaleLine();
            line.setSale(sale);
            line.setProduct(product);
            line.setQuantity(lineReq.getQuantity());
            line.setUnitPrice(unitPrice);
            line.setLineDiscount(lineReq.getLineDiscount() == null ? BigDecimal.ZERO : lineReq.getLineDiscount().max(BigDecimal.ZERO));
            TaxCalculator.stampFromProduct(line, product, taxContext);
            line.setLineNote(lineReq.getNote());
            line.setModifierSummary(lineReq.getModifierSummary());
            line.setModifierData(lineReq.getModifierData());
            line.setLineTotal(unitPrice.multiply(lineReq.getQuantity()).subtract(line.getLineDiscount()).max(BigDecimal.ZERO));
            return line;
        }).collect(Collectors.toList());

        sale.getLines().clear();
        sale.getLines().addAll(lines);

        BigDecimal subtotal = lines.stream().map(SaleLine::getLineTotal).reduce(BigDecimal.ZERO, BigDecimal::add);
        BigDecimal discount = request.getInvoiceDiscount() == null ? BigDecimal.ZERO : request.getInvoiceDiscount().max(BigDecimal.ZERO);
        if (discount.compareTo(subtotal) > 0) {
            discount = subtotal;
        }
        if (discount.signum() > 0 && policyGate != null && policyGate.isDiscountOverLimit(discount, subtotal, storeIdOf(sale))) {
            warnings.add("OFFLINE_DISCOUNT_OVER_LIMIT:" + discount.setScale(2, RoundingMode.HALF_UP).toPlainString());
        }
        BigDecimal taxable = subtotal.subtract(discount);
        BigDecimal taxAmount = TaxCalculator.applyLineTaxes(lines, discount, taxContext.inclusive());
        BigDecimal grandTotal = (taxContext.inclusive() ? taxable : taxable.add(taxAmount)).setScale(2, RoundingMode.HALF_UP);

        if (request.getClientGrandTotal() != null
                && request.getClientGrandTotal().subtract(grandTotal).abs().compareTo(new BigDecimal("0.01")) > 0) {
            warnings.add("OFFLINE_TOTAL_DIFF:client=" + request.getClientGrandTotal().toPlainString()
                    + ",server=" + grandTotal.toPlainString());
        }

        List<SaleDtos.PaymentRequest> reqPayments = request.getPayments() == null ? List.of() : request.getPayments();
        boolean positiveTotal = grandTotal.compareTo(BigDecimal.ZERO) > 0;
        if (positiveTotal && reqPayments.isEmpty()) {
            throw new ApiException("Offline sale must contain at least one payment");
        }
        BigDecimal requestTotal = BigDecimal.ZERO;
        BigDecimal cashPaid = BigDecimal.ZERO;
        for (SaleDtos.PaymentRequest pr : reqPayments) {
            BigDecimal amt = pr.getAmount() == null ? BigDecimal.ZERO : pr.getAmount();
            if (amt.compareTo(BigDecimal.ZERO) < 0 || (positiveTotal && amt.compareTo(BigDecimal.ZERO) == 0)) {
                throw new ApiException("Payment amount must be greater than zero");
            }
            if (amt.compareTo(BigDecimal.ZERO) == 0) {
                continue;
            }
            String method = normalizePaymentMethod(pr.getMethod());
            requestTotal = requestTotal.add(amt);
            if ("CASH".equalsIgnoreCase(method)) {
                cashPaid = cashPaid.add(amt);
            }
        }
        if (positiveTotal && requestTotal.compareTo(grandTotal) < 0) {
            throw new ApiException("OFFLINE_UNDERPAID: collected "
                    + requestTotal.setScale(2, RoundingMode.HALF_UP)
                    + " is less than sale total " + grandTotal.setScale(2, RoundingMode.HALF_UP));
        }
        BigDecimal appliedAmount = requestTotal.min(grandTotal);
        BigDecimal changeAmount = requestTotal.subtract(appliedAmount).max(BigDecimal.ZERO);
        BigDecimal netCash = cashPaid.subtract(changeAmount);

        sale.setSubtotal(subtotal.setScale(2, RoundingMode.HALF_UP));
        sale.setDiscountAmount(discount.setScale(2, RoundingMode.HALF_UP));
        sale.setTaxRate(TaxCalculator.blendedTaxRate(taxable, taxAmount));
        sale.setTaxAmount(taxAmount.setScale(2, RoundingMode.HALF_UP));
        sale.setGlobalTaxEnabled(taxContext.mode() != TaxCalculator.TaxMode.NONE);
        sale.setTaxMode(taxContext.mode().name());
        sale.setGrandTotal(grandTotal);
        sale.setTotalAmount(grandTotal);
        sale.setPaidAmount(appliedAmount.setScale(2, RoundingMode.HALF_UP));
        sale.setChangeAmount(changeAmount.setScale(2, RoundingMode.HALF_UP));
        sale.setNote(request.getNote());
        sale.setOrderMode(request.getOrderMode());
        sale.setExchangeRateKhr(currentKhrExchangeRate());
        Instant effectivePaidAt = clientCreated != null ? clientCreated : Instant.now();
        sale.setStatus("PAID");
        sale.setPaidAt(effectivePaidAt);
        sale.markCompleted(effectivePaidAt);

        applyStockForSale(sale, true, warnings);
        if (!warnings.isEmpty()) {
            String joined = String.join(";", warnings);
            sale.setOfflineSyncWarning(joined.length() > 500 ? joined.substring(0, 500) : joined);
        }

        Sale saved = saleRepository.saveAndFlush(sale);
        if (saved.getSaleNumber() == null) {
            final Sale numberedSale = saved;
            numberedSale.setSaleNumber(documentNumbers == null
                    ? DocumentNumberUtil.saleReceiptNumber(numberedSale)
                    : documentNumbers.saleNumber(numberedSale, () -> DocumentNumberUtil.saleReceiptNumber(numberedSale)));
            saved = saleRepository.save(numberedSale);
        }

        int payIdx = 0;
        for (SaleDtos.PaymentRequest pr : reqPayments) {
            BigDecimal amt = pr.getAmount() == null ? BigDecimal.ZERO : pr.getAmount();
            if (amt.compareTo(BigDecimal.ZERO) <= 0) {
                continue;
            }
            Payment payment = new Payment();
            payment.setSale(saved);
            payment.setShift(paymentShift);
            payment.setStore(paymentStore(paymentShift, saved));
            payment.setMethod(normalizePaymentMethod(pr.getMethod()));
            payment.setPaymentMethod(toPaymentEnum(pr.getMethod()));
            payment.setAmount(amt);
            payment.setStatus(Payment.PaymentStatus.COMPLETED);
            payment.setClientRef(paymentClientRef(effectiveClientRef, payIdx));
            payIdx++;
            Payment savedPayment = paymentRepository.save(payment);
            if (savedPayment.getReferenceNumber() == null || savedPayment.getReferenceNumber().isBlank()) {
                savedPayment.setReferenceNumber(DocumentNumberUtil.paymentReference(savedPayment));
                paymentRepository.save(savedPayment);
            }
        }

        persistInvoiceDiscount(saved, discount, request.getDiscountReason());
        if (isModuleEnabled(FeatureModuleService.CUSTOMERS_LOYALTY)) {
            loyaltyService.settlePoints(saved);
        }
        if (paymentShift != null && netCash.compareTo(BigDecimal.ZERO) > 0) {
            cashEventService.recordInternal(
                    paymentShift,
                    "SALE_CASH",
                    netCash,
                    "Offline cash sale sync",
                    saved,
                    actor);
        }
        auditService.log(actor, "OFFLINE_SALE_SYNC", "Sale", String.valueOf(saved.getId()), null, saved);
        orderAuditLogService.record(saved, saved.getDiningSession(), actor, OrderAuditLogService.SOURCE_POS_APP);

        OfflineSyncDtos.OfflineSaleSyncResponse resp = new OfflineSyncDtos.OfflineSaleSyncResponse();
        resp.setSale(toResponse(saved));
        resp.setDeduplicated(false);
        resp.setWarnings(warnings);
        return resp;
    }

    private OfflineSyncDtos.OfflineSaleSyncResponse deduplicatedOfflineResponse(Sale existing) {
        OfflineSyncDtos.OfflineSaleSyncResponse resp = new OfflineSyncDtos.OfflineSaleSyncResponse();
        resp.setSale(toResponse(existing));
        resp.setDeduplicated(true);
        String raw = existing.getOfflineSyncWarning();
        resp.setWarnings(raw == null || raw.isBlank() ? List.of() : List.of(raw.split(";")));
        return resp;
    }

    private Shift resolveShiftForOfflineSync(User actor, Long requestedShiftId, Sale sale, List<String> warnings) {
        Long storeId = storeIdOf(sale);
        if (requestedShiftId != null) {
            Shift requested = shiftRepository.findById(requestedShiftId).orElse(null);
            Long shiftStoreId = requested == null ? null
                    : (requested.getStore() != null ? requested.getStore().getId()
                    : (requested.getRegister() != null && requested.getRegister().getStore() != null
                    ? requested.getRegister().getStore().getId() : null));
            boolean storeMatches = storeId == null || shiftStoreId == null || storeId.equals(shiftStoreId);
            if (requested != null && "OPEN".equals(requested.getStatus()) && storeMatches) {
                return ShiftResolver.lockForReceiving(shiftRepository, requested);
            }
            warnings.add("SHIFT_REATTRIBUTED_FROM:" + requestedShiftId);
        }
        Shift fallback = ShiftResolver.resolveReceivingShift(shiftRepository, actor, storeId, false);
        if (fallback != null && "OPEN".equals(fallback.getStatus())) {
            return ShiftResolver.lockForReceiving(shiftRepository, fallback);
        }
        warnings.add("OFFLINE_NO_OPEN_SHIFT");
        return null;
    }

    private static Instant parseOfflineInstant(String raw) {
        if (raw == null || raw.isBlank()) {
            return null;
        }
        try {
            return Instant.parse(raw.trim());
        } catch (Exception ignored) {
            return null;
        }
    }

    @Transactional
    public SaleDtos.SaleResponse hold(Long id) {
        Sale sale = saleRepository.findById(id).orElseThrow(() -> new ApiException("Sale not found"));
        requireSaleStoreMutable(sale);
        if ("PAID".equals(sale.getStatus()) || "VOID".equals(sale.getStatus()) || "REFUNDED".equals(sale.getStatus())
                || "CREDIT".equals(sale.getStatus()) || isFinanciallyCompleted(sale)) {
            throw new ApiException("Cannot hold finalized sale");
        }
        sale.setStatus("HOLD");
        return toResponse(saleRepository.save(sale));
    }

    @Transactional
    public SaleDtos.SaleResponse resume(Long id) {
        Sale sale = saleRepository.findById(id).orElseThrow(() -> new ApiException("Sale not found"));
        requireSaleStoreMutable(sale);
        if (!"HOLD".equals(sale.getStatus())) {
            throw new ApiException("Sale is not on hold");
        }
        sale.setStatus("DRAFT");
        return toResponse(saleRepository.save(sale));
    }

    /**
     * Accepts a customer/waiter-submitted order (SUBMITTED -&gt; ACCEPTED) and
     * creates exactly one kitchen ticket for it. Never touches
     * {@link Sale#getStatus()} — see {@link Sale#getAcceptanceStatus()}'s
     * doc comment for why this is intentionally orthogonal to the
     * sale/ticket lifecycle.
     *
     * <p>Kitchen-ticket creation ({@link KitchenTicketService#create}) runs
     * inside this same {@code @Transactional} method (default {@code
     * REQUIRED} propagation, so it joins this transaction rather than
     * opening its own) and, deliberately, <em>before</em> {@link
     * QrOrderBroadcastService#broadcastOrderAccepted}: if ticket creation
     * fails for any reason (including its own duplicate-ticket guard), the
     * whole transaction — the sale's acceptance included — rolls back
     * together, and no {@code ORDER_ACCEPTED} broadcast is sent for an
     * acceptance that didn't actually persist. {@code create} already
     * source-agnostically preserves the sale's table, order number, items,
     * quantities and modifiers, and publishes the existing {@code
     * KITCHEN_TICKET_CREATED} event itself.
     */
    @Transactional
    public SaleDtos.SaleResponse accept(Long id) {
        Sale sale = saleRepository.findById(id).orElseThrow(() -> new ApiException("Sale not found"));
        requireSaleStoreMutable(sale);
        requireSubmittedForReview(sale, "accept");
        sale.setAcceptanceStatus("ACCEPTED");
        sale.setAcceptedAt(Instant.now());
        sale.setAcceptedBy(currentActorOrNull());
        assignStoreIfMissing(sale); // a QR order has no store until staff take it
        Sale saved = saleRepository.save(sale);
        // Automatic send — silently skipped while kitchen sending is off (not
        // an error: acceptance itself must still succeed). The order simply
        // has no kitchen ticket yet, which is already the queue; staff catch
        // it up with the existing Send to Kitchen action once it's back on.
        if (isModuleEnabled(FeatureModuleService.KITCHEN_DISPLAY)
                && businessSettingsRepository.findFirstByOrderByIdAsc().map(BusinessSettings::isKitchenSendEnabled).orElse(false)) {
            kitchenTicketService.create(saved.getId());
        }
        broadcastService.broadcastOrderAccepted(saved);
        return toResponse(saved);
    }

    /**
     * Rejects a customer/waiter-submitted order (SUBMITTED -&gt; REJECTED).
     * See {@link #accept}'s doc comment. Broadcasts {@code ORDER_REJECTED}
     * (see {@link QrOrderBroadcastService#broadcastOrderRejected}) so the
     * Waiter app and other POS terminals learn the order was rejected
     * instead of it silently sitting there — the same "broadcast after
     * save, inside this transaction" placement {@link #accept} uses for
     * {@code ORDER_ACCEPTED}.
     */
    @Transactional
    public SaleDtos.SaleResponse reject(Long id) {
        Sale sale = saleRepository.findById(id).orElseThrow(() -> new ApiException("Sale not found"));
        requireSaleStoreMutable(sale);
        requireSubmittedForReview(sale, "reject");
        sale.setAcceptanceStatus("REJECTED");
        sale.setRejectedAt(Instant.now());
        sale.setRejectedBy(currentActorOrNull());
        Sale saved = saleRepository.save(sale);
        broadcastService.broadcastOrderRejected(saved);
        return toResponse(saved);
    }

    /**
     * Every still-SUBMITTED order, in the exact wire shape the live
     * {@code /ws/qr-orders} NEW_ORDER event uses — the catch-up counterpart
     * to that feed for a POS terminal that was closed or disconnected when
     * an order actually came in. The live broadcast has no queue/replay of
     * its own (see {@link QrOrderBroadcastService}'s class doc comment), so
     * without this, an order submitted while every terminal was offline
     * would never surface a notification at all, even after a terminal
     * opens later — the order itself is still safely sitting there
     * (visible on Held Tickets), just never flagged. Called once when the
     * POS's WebSocket connection (re)establishes — see
     * {@code order_notifications_provider.dart}.
     */
    @Transactional(readOnly = true)
    public List<Map<String, Object>> pendingOrderNotifications() {
        // the same store scope as the live feed: a POS is told about its own store's orders (AUDIT: all, the excess logged)
        return scopedToCallersStores(saleRepository.findAllByAcceptanceStatusOrderByCreatedAtAsc("SUBMITTED"), "pending order").stream()
                .map(sale -> broadcastService.orderPayload("NEW_ORDER", sale, 0, sale.getCreatedAt()))
                .toList();
    }

    /** Rows of the orders the caller may see by store: their stores in ENFORCE, everything (the excess logged) in AUDIT; no scope guard = unchanged. */
    private List<Sale> scopedToCallersStores(List<Sale> sales, String what) {
        if (storeScope == null) {
            return sales;
        }
        StoreScopeGuard.ListScope scope = storeScope.listScope(null, what);
        List<Sale> rows = storeScope.filterRows(scope, sales, SaleStores::idOf);
        return storeScope.hideUnassigned(rows, SaleStores::idOf);
    }

    /** Only a SUBMITTED order can be accepted or rejected — also blocks doing either twice. */
    private void requireSubmittedForReview(Sale sale, String action) {
        if (!"SUBMITTED".equals(sale.getAcceptanceStatus())) {
            throw new ApiException("Cannot " + action + " an order with acceptance status "
                    + (sale.getAcceptanceStatus() == null ? "NONE" : sale.getAcceptanceStatus()));
        }
    }

    private User currentActorOrNull() {
        return userRepository.findByEmail(SecurityUtil.currentUsername()).orElse(null);
    }

    @Transactional
    public SaleDtos.SaleResponse update(Long id, SaleDtos.SaleCreateRequest request) {
        // Locked so the history check below cannot be overtaken by a delivery that is committing.
        Sale sale = saleRepository.findByIdForUpdate(id).orElseThrow(() -> new ApiException("Sale not found"));
        requireSaleStoreMutable(sale);
        if (sale.getPaidAmount() != null && sale.getPaidAmount().compareTo(BigDecimal.ZERO) > 0) {
            throw new ApiException("Sale cannot be edited after payment has started");
        }
        if ("PAID".equals(sale.getStatus()) || "VOID".equals(sale.getStatus()) || "REFUNDED".equals(sale.getStatus())
                || "PARTIALLY_REFUNDED".equals(sale.getStatus()) || "CREDIT".equals(sale.getStatus())) {
            throw new ApiException("Sale cannot be edited after payment has started");
        }
        // A rejected order stays status HOLD (see #reject) even though it's
        // excluded from its session's billable total, so it can outlive the
        // session's close — block edits to it directly so a closed tab can
        // never receive another order.
        if (sale.getDiningSession() != null && "CLOSED".equals(sale.getDiningSession().getStatus())) {
            throw new ApiException("Cannot edit this order — its dining session has already been closed");
        }
        requireValidSaleLineQuantities(request); // input-only: before the loaded sale is changed at all
        // update() replaces every line with a new one: lines that stock moved for, or that a delivery note points at,
        // would lose their history (or fail on the delivery-note foreign key). Refused before anything is changed.
        requireNoStockOrDeliveryHistory(sale, "edited");
        sale.setDisplayName(trimToNull(request.getDisplayName()));
        if (request.getCustomerId() != null) {
            sale.setCustomer(customerRepository.findById(request.getCustomerId()).orElse(null));
        } else {
            sale.setCustomer(null);
        }
        sale.setOrderDate(parseDateOrDefault(request.getOrderDate(), sale.getOrderDate() != null ? sale.getOrderDate() : BusinessTime.today()));
        sale.setDeliveryDate(parseDate(request.getDeliveryDate()));
        sale.setPaymentTerms(resolvePaymentTerms(request.getPaymentTerms(), sale.getCustomer()));
        sale.setDeliveryCharge(safeAmount(request.getDeliveryCharge()));
        sale.setOtherCharge(safeAmount(request.getOtherCharge()));
        sale.setDepositAmount(safeAmount(request.getDepositAmount()));
        sale.getLines().clear();
        // Read once per sale: every line is stamped with, and the sale freezes,
        // the Global Tax switch as it is right now.
        final TaxCalculator.TaxContext taxContext = TaxCalculator.TaxContext.resolve(businessSettingsRepository);
        List<SaleLine> lines = request.getLines().stream().map(lineReq -> {
            Product product = productRepository.findById(lineReq.getProductId())
                    .orElseThrow(() -> new ApiException("Product not found"));
            QuantityMath.requireUnitQuantity(lineReq.getQuantity(), "Line quantity", ProductUnitRules.saleAllowsFraction(product));
            BigDecimal unitPrice = resolveUnitPriceWithModifiers(lineReq, product, sale.getCustomer());
            SaleLine line = new SaleLine();
            line.setSale(sale);
            line.setProduct(product);
            line.setQuantity(lineReq.getQuantity());
            line.setUnitPrice(unitPrice);
            line.setLineDiscount(lineReq.getLineDiscount() == null ? BigDecimal.ZERO : lineReq.getLineDiscount());
            TaxCalculator.stampFromProduct(line, product, taxContext);
            line.setLineNote(lineReq.getNote());
            line.setModifierSummary(lineReq.getModifierSummary());
            line.setModifierData(lineReq.getModifierData());
            BigDecimal lineTotal = unitPrice.multiply(lineReq.getQuantity())
                    .subtract(line.getLineDiscount());
            line.setLineTotal(lineTotal);
            return line;
        }).collect(Collectors.toList());
        sale.getLines().clear();
        sale.getLines().addAll(lines);
        // Skip stock validation for estimates (they don't deduct stock)
        if (sale.getStatus() == null || !sale.getStatus().startsWith("ESTIMATE")) {
            validateSaleStockAvailable(sale, false, null);
        }

        enforcePricingPolicy(request, sale);
        BigDecimal subtotal = lines.stream().map(SaleLine::getLineTotal).reduce(BigDecimal.ZERO, BigDecimal::add);
        sale.setSubtotal(subtotal);
        BigDecimal rewardDiscount = loyaltyService.applyReward(sale, request.getRedeemedRewardId());
        enforceRewardDiscount(request.getApprovalTokens(), sale, rewardDiscount, subtotal);
        BigDecimal discount = (request.getInvoiceDiscount() == null ? BigDecimal.ZERO : request.getInvoiceDiscount())
                .add(rewardDiscount);
        BigDecimal taxable = subtotal.subtract(discount);
        BigDecimal taxAmount = TaxCalculator.applyLineTaxes(lines, discount, taxContext.inclusive());
        BigDecimal grandTotal = (taxContext.inclusive() ? taxable : taxable.add(taxAmount))
                .add(sale.getDeliveryCharge()).add(sale.getOtherCharge());
        sale.setDiscountAmount(discount);
        sale.setTaxRate(TaxCalculator.blendedTaxRate(taxable, taxAmount));
        sale.setTaxAmount(taxAmount);
        sale.setGlobalTaxEnabled(taxContext.mode() != TaxCalculator.TaxMode.NONE);
        sale.setTaxMode(taxContext.mode().name());
        sale.setGrandTotal(grandTotal);
        sale.setTotalAmount(grandTotal);
        sale.setNote(request.getNote());
        sale.setOrderMode(request.getOrderMode());
        sale.setDeliveryRecipientName(request.getDeliveryRecipientName());
        sale.setDeliveryPhone(request.getDeliveryPhone());
        sale.setDeliveryAddress(request.getDeliveryAddress());
        sale.setDeliveryLandmark(request.getDeliveryLandmark());
        sale.setDeliveryNote(request.getDeliveryNote());

        // Preserve estimate expiry date on update
        if (request.getEstimateExpiryDate() != null) {
            LocalDate expiry = parseDate(request.getEstimateExpiryDate());
            if (expiry != null) {
                sale.setEstimateExpiryDate(expiry);
            }
        }

        Sale saved = saleRepository.save(sale);
        persistInvoiceDiscount(saved, discount, request.getDiscountReason());
        return toResponse(saved);
    }

    @Transactional(readOnly = true)
    public SaleDtos.SaleResponse getById(Long id) {
        Sale sale = saleRepository.findById(id).orElseThrow(() -> new ApiException("Sale not found"));
        requireSaleStoreVisible(sale);
        return toResponse(sale);
    }

    @Transactional
    public SaleDtos.SaleResponse voidSale(Long id, String reason) {
        return voidSale(id, reason, null);
    }

    /** @param approvalToken a manager's one-time approval (action VOID_SALE, this sale, its total); needed unless the caller holds VOID_SALE */
    @Transactional
    public SaleDtos.SaleResponse voidSale(Long id, String reason, String approvalToken) {
        // Locked and re-read before any mutable state is judged, so a delivery that is committing is seen, not raced.
        Sale sale = saleRepository.findByIdForUpdate(id).orElseThrow(() -> new ApiException("Sale not found"));
        requireSaleStoreMutable(sale);
        Long voidApproverId = requireVoidApproval(sale, approvalToken, "void");
        requireVoidReason(sale, reason);
        boolean wasCredit = sale.getCreditIssuedAt() != null;
        boolean hadRepayments = wasCredit && sale.getPaidAmount() != null
                && sale.getPaidAmount().compareTo(BigDecimal.ZERO) > 0;
        if (hadRepayments) {
            // A credit sale that already collected repayments must never just
            // disappear — the customer's balance/history has to stay
            // traceable. Cancel via refund instead, which preserves history.
            throw new ApiException("Cannot void a credit sale with recorded repayments — refund instead");
        }
        if (isFinanciallyCompleted(sale)) {
            // A completed sale is history (Daily, X and Z count it): "void" then means a full refund of everything paid,
            // authorised by this void approval, recorded with the void's reason, user and approver.
            return voidCompletedSale(sale, reason, voidApproverId);
        }
        requireNoRecordedPayments(sale);
        requireNotFinanciallyCompleted(sale, "void");
        // Stock that moved for a not-yet-completed sale moved through a delivery note, which deducts the raw sale
        // quantity with no unit conversion and no record of what it took. Restoring it from today's product settings
        // would be a guess, so the void is refused instead; nothing below has run yet.
        requireNoStockOrDeliveryHistory(sale, "voided");
        // A sale whose stock was already deducted (credit, or paid) must give it back: otherwise the
        // sale vanishes from revenue and COGS but the goods stay written off.
        restoreDeductedStock(sale);
        sale.setStatus("VOID");
        if (kitchenTicketService != null) {
            kitchenTicketService.cancelBySaleIdIfActive(sale.getId());
        }
        if (reason != null && !reason.isBlank()) {
            sale.setNote(reason);
        }
        markVoided(sale, reason, voidApproverId);
        // Defensive only: the POS UI never voids a sale that's already
        // reached PAID (see #restore's doc comment above — every ticket a
        // cashier can actually void here is still HOLD/IN_PROGRESS/DRAFT,
        // so isPointsApplied() is always false in practice). This endpoint
        // technically allows voiding a paid sale, though, so treat it
        // exactly like a full refund's loyalty reversal rather than
        // silently leaving points stranded. Ledger-guarded, so calling
        // voidSale twice on the same sale reverses nothing the second time.
        if (sale.isPointsApplied()) {
            loyaltyService.reverseForRefund(sale, true);
        }
        Sale saved = saleRepository.save(sale);
        var actor = userRepository.findByEmail(SecurityUtil.currentUsername()).orElse(null);
        auditService.log(actor, "SALE_VOID", "Sale", String.valueOf(saved.getId()), null, saved);
        return toResponse(saved);
    }

    /**
     * A void only flips the sale and returns stock; it never reverses payments. So a sale that
     * has taken money (PAID, partially paid, or any Payment row) must not be voided - it would
     * read VOID while the payment still counts in cash and collections. Refunding is the path
     * that reverses the payment.
     */
    /**
     * A sale that has been financially completed (PAID, CREDIT, refunded in part or in full, or simply stamped with
     * {@code completed_at}) is history: Daily, X and Z already count it. It can never go back to the pre-sale ticket
     * lifecycle, whatever the state of its shift. Corrections of a completed sale are refunds / credit returns.
     */
    private static boolean isFinanciallyCompleted(Sale sale) {
        String status = sale.getStatus();
        return sale.getCompletedAt() != null
                || "PAID".equals(status) || "CREDIT".equals(status)
                || "PARTIALLY_REFUNDED".equals(status) || "REFUNDED".equals(status);
    }

    private void requireNotFinanciallyCompleted(Sale sale, String operation) {
        if (isFinanciallyCompleted(sale)) {
            throw new ApiException("Cannot " + operation + " a completed sale — it is already part of the financial "
                    + "history; refund or return it instead");
        }
    }

    // ── Phase 2B-3b.64B guards: refunded sales cannot take new money, and lines with stock history cannot be erased ─────

    /**
     * Payment guard. A refunded or partially refunded sale must never take a new payment: it would turn REFUNDED back
     * into PAID, and (the refund having cleared its stock marker) deduct the refunded stock a second time. Runs on the
     * locked sale before anything is written.
     *
     * <p>Deliberately silent for the sales {@link #pay} already answers itself, so none of its existing behaviour moves:
     * VOID and CREDIT (their own rejections), PAID, and any sale that is already fully paid - including a credit sale
     * whose return left nothing owing - which keeps returning the sale unchanged.
     */
    private void requireNoRefundHistoryForPayment(Sale sale, String action) {
        String status = sale.getStatus();
        if ("VOID".equals(status) || "CREDIT".equals(status) || "PAID".equals(status)) {
            return;
        }
        BigDecimal paid = sale.getPaidAmount();
        BigDecimal total = sale.getGrandTotal();
        if (paid != null && total != null && paid.compareTo(total) >= 0) {
            return;
        }
        if ("REFUNDED".equals(status) || "PARTIALLY_REFUNDED".equals(status) || hasRefundEvidence(sale)) {
            throw new ApiException("Cannot " + action + " a refunded or partially refunded sale");
        }
    }

    /**
     * Credit guard: a partially refunded sale cannot be converted to credit (it would add a receivable for the refunded
     * part and re-deduct its stock). VOID, REFUNDED, PAID and CREDIT keep the rejections {@link #credit} already has.
     */
    private void requireNoRefundHistoryForCredit(Sale sale) {
        String status = sale.getStatus();
        if ("VOID".equals(status) || "REFUNDED".equals(status) || "PAID".equals(status) || "CREDIT".equals(status)) {
            return;
        }
        if ("PARTIALLY_REFUNDED".equals(status)) {
            throw new ApiException("Cannot credit a partially refunded sale");
        }
        if (hasRefundEvidence(sale)) {
            throw new ApiException("Cannot credit a sale that has been refunded");
        }
    }

    /** Evidence of an earlier refund that the status alone might not show: a refunded line quantity or a credit return. */
    private boolean hasRefundEvidence(Sale sale) {
        if (sale.getCreditReturnAmount() != null && sale.getCreditReturnAmount().signum() > 0) {
            return true;
        }
        for (SaleLine line : sale.getLines()) {
            if (line.getRefundedQuantity() != null && line.getRefundedQuantity().signum() > 0) {
                return true;
            }
        }
        return false;
    }

    /**
     * True when any of these lines has stock history: stock deducted for it, a delivered quantity, or a delivery-note line
     * (of any note, cancelled included) pointing at it. Package-private: held-ticket mutations use it too.
     *
     * <p>Before the deduction ledger exists nothing records what a deduction actually took, so a line like this can be
     * neither restored reliably nor erased without losing its history (or failing on the delivery-note foreign key).
     */
    boolean hasStockOrDeliveryHistory(java.util.Collection<SaleLine> lines) {
        if (lines == null || lines.isEmpty()) {
            return false;
        }
        List<Long> persistedLineIds = new java.util.ArrayList<>();
        for (SaleLine line : lines) {
            if ((line.getStockDeductedQuantity() != null && line.getStockDeductedQuantity().signum() > 0)
                    || (line.getDeliveredQuantity() != null && line.getDeliveredQuantity().signum() > 0)) {
                return true;
            }
            if (line.getId() != null) {
                persistedLineIds.add(line.getId());
            }
        }
        return !persistedLineIds.isEmpty() && saleRepository.countDeliveryNoteLinesForSaleLines(persistedLineIds) > 0;
    }

    /** @throws ApiException (HTTP 400) when {@link #hasStockOrDeliveryHistory} is true; nothing has been written by then. */
    void requireNoStockOrDeliveryHistory(java.util.Collection<SaleLine> lines, String blockedPhrase) {
        if (hasStockOrDeliveryHistory(lines)) {
            throw new ApiException(blockedPhrase + ": stock was already deducted for it, or a delivery note exists for one "
                    + "of its items, and that cannot be undone automatically yet. Ask a manager to resolve it.");
        }
    }

    private void requireNoStockOrDeliveryHistory(Sale sale, String action) {
        requireNoStockOrDeliveryHistory(sale.getLines(), "This sale cannot be " + action);
    }

    private void requireNoRecordedPayments(Sale sale) {
        String status = sale.getStatus();
        boolean paidStatus = "PAID".equals(status) || "REFUNDED".equals(status) || "PARTIALLY_REFUNDED".equals(status);
        boolean hasPaidAmount = sale.getPaidAmount() != null && sale.getPaidAmount().compareTo(BigDecimal.ZERO) > 0;
        boolean hasPaymentRows = sale.getId() != null && paymentRepository.countBySaleId(sale.getId()) > 0;
        if (paidStatus || hasPaidAmount || hasPaymentRows) {
            throw new ApiException("Cannot void a sale that has recorded payments — refund it instead so the payment is reversed");
        }
    }

    /**
     * Reverses a mistaken cancellation — the inverse of {@link #voidSale}/
     * {@link HeldTicketService#softDelete}, for a cashier who voided/deleted
     * a ticket by accident and wants to bring it back editable exactly as
     * it was.
     *
     * <p>Deliberately limited to a ticket that was never actually paid
     * (({@code !sale.isStockApplied()}): the app's real void path —
     * "Delete ticket" in the Held Tickets dialog, {@link
     * HeldTicketService#softDelete} — only ever acts on a still-HOLD/
     * IN_PROGRESS/DRAFT ticket, so every voided ticket a cashier will
     * actually encounter here has never had stock deducted or a payment
     * recorded. A sale voided via {@link #voidSale} AFTER reaching PAID —
     * which this app's UI never actually does, but the endpoint allows —
     * would need stock reversal and payment-record handling this method
     * doesn't attempt, so it's refused rather than silently mishandled.
     *
     * <p>Requires manager approval ({@link #verifyRestoreApproval}), same
     * step-up-credentials shape {@link #verifyRefundApproval} uses —
     * un-cancelling an order is sensitive the same way refunding one is.
     *
     * <p>Re-resolves the table's dining session via {@link
     * DiningSessionService#getOrOpenActiveSession} rather than reusing
     * {@code sale.getDiningSession()} as-is — that session may have since
     * closed (the table was freed and reseated) — joining whatever session
     * is open for the table *now* (or opening a new one) is the same rule
     * every other "attach this ticket to its table" path already follows
     * (see {@code HeldTicketService.upsert}'s identical call).
     */
    @Transactional
    public SaleDtos.SaleResponse restore(Long id, SaleDtos.RestoreRequest request) {
        Sale sale = saleRepository.findById(id).orElseThrow(() -> new ApiException("Sale not found"));
        requireSaleStoreMutable(sale);
        if (!"VOID".equals(sale.getStatus())) {
            throw new ApiException("Only a voided ticket can be restored");
        }
        if (sale.isStockApplied() || sale.getCreditIssuedAt() != null
                || (sale.getPaidAmount() != null && sale.getPaidAmount().signum() > 0)) {
            throw new ApiException("This order was already paid before being cancelled — it can't be restored");
        }
        verifyRestoreApproval(sale, request);

        sale.setStatus("HOLD");
        sale.setClosedReason(null);
        RestaurantTable table = sale.getTable();
        if (table != null) {
            var actor = userRepository.findByEmail(SecurityUtil.currentUsername()).orElse(null);
            sale.setDiningSession(diningSessionService.getOrOpenActiveSession(table, actor));
            if ("AVAILABLE".equals(table.getStatus())) {
                table.setStatus("OCCUPIED");
                tableRepository.save(table);
            }
        }
        Sale saved = saleRepository.save(sale);
        var actor = userRepository.findByEmail(SecurityUtil.currentUsername()).orElse(null);
        auditService.log(actor, "SALE_RESTORE", "Sale", String.valueOf(saved.getId()), null, saved);
        return toResponse(saved);
    }

    /** @return the approving manager's user id, or null when the caller held the right or AUDIT mode let it through. */
    private Long requireVoidApproval(Sale sale, String approvalToken, String what) {
        if (policyGate == null) {
            return null;
        }
        return policyGate.require(PolicyGate.Rule.VOID_WITHOUT_APPROVAL, approvalToken == null ? null : List.of(approvalToken), sale.getId(),
                sale.getGrandTotal(), storeIdOf(sale), sale.getId(), what + " of a " + sale.getStatus() + " sale").orElse(null);
    }

    /** A void needs a reason: ENFORCE refuses a blank one (400), AUDIT mode allows it and logs the violation. */
    private static String displayName(User user) {
        return user.getFullName() != null && !user.getFullName().isBlank() ? user.getFullName() : user.getEmail();
    }

    void requireVoidReason(Sale sale, String reason) {
        if (policyGate == null || (reason != null && !reason.isBlank())) {
            return;
        }
        if (policyGate.enforces(PolicyGate.Rule.VOID_NO_REASON)) {
            throw new ApiException("A reason is required to void a sale");
        }
        policyGate.logViolation(PolicyGate.Rule.VOID_NO_REASON, storeIdOf(sale), sale.getId(), sale.getGrandTotal(), "void without a reason");
    }

    /** Who voided it, when, why and who approved it - kept on the sale itself (sales.voided_at / voided_by_id / void_reason / void_approver_id). */
    void markVoided(Sale sale, String reason, Long approverId) {
        sale.setVoidedAt(java.time.Instant.now());
        sale.setVoidedBy(userRepository.findByEmail(SecurityUtil.currentUsername()).orElse(null));
        sale.setVoidReason(reason == null || reason.isBlank() ? null : (reason.length() > 500 ? reason.substring(0, 500) : reason));
        sale.setVoidApprover(approverId == null ? null : userRepository.findById(approverId).orElse(null));
    }

    /**
     * Voiding a PAID sale: one full refund of everything paid, per payment method (the last one takes any remainder), with the
     * stock, loyalty and drawer effects of a refund. The void approval stands in for the refund approval. The sale ends REFUNDED
     * (not VOID) so Daily, X and Z read it as the refund it is; the void's reason, user and approver are recorded on it.
     * Credit sales and sales already refunded in part are not voided: they are corrected by a return or a refund.
     */
    private SaleDtos.SaleResponse voidCompletedSale(Sale sale, String reason, Long approverId) {
        if (!"PAID".equals(sale.getStatus()) || sale.getCreditIssuedAt() != null) {
            // credit sales and sales already refunded in part or in full are corrected by a return or a refund
            requireNotFinanciallyCompleted(sale, "void");
        }
        BigDecimal paid = sale.getPaidAmount() == null ? BigDecimal.ZERO : sale.getPaidAmount();
        if (paid.signum() <= 0) {
            throw new ApiException("Nothing was paid on this sale, so there is nothing to give back");
        }
        List<Payment> validPayments = new java.util.ArrayList<>();
        for (Payment p : paymentRepository.findBySaleIdOrderByCreatedAtAscIdAsc(sale.getId())) {
            if (p.getAmount() == null || p.getAmount().signum() <= 0 || p.getStatus() == Payment.PaymentStatus.REFUNDED
                    || p.getStatus() == Payment.PaymentStatus.VOID || p.getStatus() == Payment.PaymentStatus.FAILED) {
                continue;
            }
            validPayments.add(p);
        }
        java.util.Map<String, BigDecimal> byMethod = new java.util.LinkedHashMap<>();
        List<BigDecimal> kept = PaymentNetting.keptAmounts(validPayments, paid);
        for (int idx = 0; idx < validPayments.size(); idx++) {
            BigDecimal keptAmt = kept.get(idx);
            if (keptAmt.signum() > 0) {
                byMethod.merge(normalizePaymentMethod(validPayments.get(idx).getMethod()), keptAmt, BigDecimal::add);
            }
        }
        if (byMethod.isEmpty()) {
            byMethod.put("CASH", paid);
        }
        User approver = approverId == null ? null : userRepository.findById(approverId).orElse(null);
        BigDecimal left = paid;
        int i = 0;
        for (java.util.Map.Entry<String, BigDecimal> e : byMethod.entrySet()) {
            boolean last = ++i == byMethod.size();
            BigDecimal part = last ? left : e.getValue().min(left);
            if (part.signum() <= 0) {
                continue;
            }
            SaleDtos.RefundRequest rr = new SaleDtos.RefundRequest();
            rr.setAmount(part);
            rr.setMethod(e.getKey());
            rr.setReason("Void" + (reason == null || reason.isBlank() ? "" : ": " + reason));
            refundLocked(sale, rr, true, approver);
            left = left.subtract(part);
        }
        markVoided(sale, reason, approverId);
        Sale saved = saleRepository.save(sale);
        var actor = userRepository.findByEmail(SecurityUtil.currentUsername()).orElse(null);
        auditService.log(actor, "SALE_VOID", "Sale", String.valueOf(saved.getId()), null,
                "Completed sale voided by full refund of " + paid + ", reason=" + reason + ", approver=" + (approver == null ? "-" : approver.getEmail()));
        return toResponse(saved);
    }

    private boolean mayApprove(User manager, java.util.List<String> permissions) {
        if (approvalService != null) {
            return approvalService.holdsAny(manager, permissions);
        }
        // hand-built instance (no policy wiring): the roles that hold the right in the seed
        return manager.getRoles().stream().anyMatch(r -> "MANAGER".equals(r.getName()) || "OWNER".equals(r.getName()));
    }

    private void verifyRestoreApproval(Sale sale, SaleDtos.RestoreRequest request) {
        if (request != null && request.getApprovalToken() != null && !request.getApprovalToken().isBlank() && approvalService != null) {
            if (approvalService.consume(request.getApprovalToken(), "RESTORE_SALE", sale.getId(), sale.getGrandTotal(),
                    "RESTORE_SALE:sale:" + sale.getId()).isEmpty()) {
                throw new ApiException("The manager approval is invalid, expired, already used or for another action");
            }
            return;
        }
        if (request == null || request.getManagerEmail() == null || request.getManagerEmail().isBlank()) {
            throw new ApiException("Manager email is required to restore a voided order");
        }
        String me = SecurityUtil.currentUsername();
        if (me != null && me.equalsIgnoreCase(request.getManagerEmail().trim())
                && !com.kaknnea.pos.util.RoleUtil.hasRole("OWNER")) {
            throw new ApiException("Separation of duties: another manager or owner must approve restoring a voided order");
        }
        if (request.getManagerPassword() == null || request.getManagerPassword().isBlank()) {
            throw new ApiException("Manager password is required to restore a voided order");
        }
        User manager = userRepository.findByEmail(request.getManagerEmail().trim())
                .orElseThrow(() -> new ApiException("Manager not found"));
        requireActiveApprover(manager);
        if (!mayApprove(manager, PosPermissions.RESTORE)) {
            throw new ApiException("User does not have manager privileges");
        }
        if (!passwordEncoder.matches(request.getManagerPassword(), manager.getPasswordHash())) {
            recordApproverFailure(manager);
            throw new ApiException("Invalid manager credentials");
        }
    }

    public SaleDtos.SaleResponse deleteSale(Long id, String reason) {
        return deleteSale(id, reason, null);
    }

    /** A sale is never deleted, only voided: "delete" is the void path under its old name and follows the same approval rule. */
    @Transactional
    public SaleDtos.SaleResponse deleteSale(Long id, String reason, String approvalToken) {
        Sale sale = saleRepository.findByIdForUpdate(id).orElseThrow(() -> new ApiException("Sale not found"));
        requireSaleStoreMutable(sale);
        Long deleteApproverId = requireVoidApproval(sale, approvalToken, "delete");
        requireVoidReason(sale, reason);
        requireNoRecordedPayments(sale);
        requireNotFinanciallyCompleted(sale, "delete");
        // deleteSale never restored stock; with stock or delivery history that would silently leave it deducted.
        requireNoStockOrDeliveryHistory(sale, "deleted");
        sale.setStatus("VOID");
        if (kitchenTicketService != null) {
            kitchenTicketService.cancelBySaleIdIfActive(sale.getId());
        }
        String deleteReason = reason != null && !reason.isBlank() ? reason : "Deleted by user";
        sale.setNote(deleteReason);
        markVoided(sale, deleteReason, deleteApproverId);
        Sale saved = saleRepository.save(sale);
        var actor = userRepository.findByEmail(SecurityUtil.currentUsername()).orElse(null);
        auditService.log(actor, "SALE_DELETE", "Sale", String.valueOf(saved.getId()), null, saved);
        return toResponse(saved);
    }

    @Transactional
    public SaleDtos.SaleResponse pay(Long id, SaleDtos.PayRequest request) {
        return pay(id, request, true, true);
    }

    /**
     * @param closeSessionIfSettled whether to auto-close this Sale's dining
     * session once nothing billable is left on it (see
     * {@link #closeSessionIfFullySettled}) — {@code true} for the public
     * per-Sale entry point above, {@code false} when called from
     * {@link #settleBillableSales} (itself driven by {@link #payDiningSessionBill}/
     * {@link #payCombinedDiningSessionBills}), which already closes the
     * session itself exactly once after settling every billable Sale on it.
     * Without this flag, the last Sale settled inside that loop would close
     * the session from in here, and the bulk method's own subsequent
     * {@link DiningSessionService#closeSession} call would then fail with a
     * plain "already closed" {@link ApiException} instead of succeeding —
     * this keeps that already-working bulk flow completely unchanged.
     * @param settleLoyalty whether to call {@link LoyaltyService#settlePoints}
     * once this Sale is fully paid — {@code true} everywhere except a
     * combined multi-table payment with {@code loyaltyCombinedRedeemEnabled}
     * off (see {@link #payCombinedDiningSessionBills}), which must stay
     * completely loyalty-blind even for a Sale that already carries a
     * customer from whenever it was created.
     */
    private SaleDtos.SaleResponse pay(Long id, SaleDtos.PayRequest request, boolean closeSessionIfSettled,
            boolean settleLoyalty) {
        // Row lock first (the same lock refund and confirm take): a refund that is committing right now is seen, not raced.
        Sale sale = saleRepository.findByIdForUpdate(id).orElseThrow(() -> new ApiException("Sale not found"));
        requireSaleStoreMutable(sale);
        // Before the shift is resolved (and locked) and long before any payment row, customer, loyalty, cash or stock write.
        requireNoRefundHistoryForPayment(sale, "take a payment on");
        Shift paymentShift = resolveShiftForSaleProcessing(sale);
        if ("VOID".equals(sale.getStatus())) {
            throw new ApiException("Cannot pay voided sale");
        }
        if ("CREDIT".equals(sale.getStatus())) {
            throw new ApiException("Cannot pay credit sale");
        }
        if ("PAID".equals(sale.getStatus())
                || (sale.getGrandTotal() != null && sale.getGrandTotal().compareTo(BigDecimal.ZERO) > 0
                    && sale.getPaidAmount().compareTo(sale.getGrandTotal()) >= 0)) {
            if (closeSessionIfSettled && "PAID".equals(sale.getStatus())) {
                closeSessionIfFullySettled(sale);
            }
            return toResponse(sale);
        }
        String payClientRef = trimToNull(request.getClientRef());
        if (payClientRef != null && paymentRepository.existsBySaleIdAndClientRef(sale.getId(), paymentClientRef(payClientRef, 0))) {
            return toResponse(sale);
        }
        validateSaleStockAvailable(sale, paymentShift);
        BigDecimal remainingBeforePayment = sale.getGrandTotal().subtract(sale.getPaidAmount());
        BigDecimal requestTotal = BigDecimal.ZERO;
        BigDecimal nonCashTotal = BigDecimal.ZERO;
        boolean positiveTotal = sale.getGrandTotal() != null && sale.getGrandTotal().compareTo(BigDecimal.ZERO) > 0;
        for (SaleDtos.PaymentRequest pr : request.getPayments()) {
            String normalizedMethod = normalizePaymentMethod(pr.getMethod());
            BigDecimal amount = pr.getAmount() == null ? BigDecimal.ZERO : pr.getAmount();
            if (amount.compareTo(BigDecimal.ZERO) < 0 || (positiveTotal && amount.compareTo(BigDecimal.ZERO) == 0)) {
                throw new ApiException("Payment amount must be greater than zero");
            }
            if (amount.compareTo(BigDecimal.ZERO) == 0) {
                continue;
            }
            requestTotal = requestTotal.add(amount);
            if (!"CASH".equals(normalizedMethod)) {
                nonCashTotal = nonCashTotal.add(amount);
            }
        }
        if (positiveTotal && requestTotal.compareTo(BigDecimal.ZERO) <= 0) {
            throw new ApiException("At least one payment amount is required");
        }
        if (nonCashTotal.compareTo(remainingBeforePayment) > 0) {
            throw new ApiException("Non-cash payment cannot exceed the remaining balance");
        }
        BigDecimal appliedAmount = requestTotal.min(remainingBeforePayment);
        BigDecimal changeAmount = requestTotal.subtract(appliedAmount);

        int paymentIndex = 0;
        for (SaleDtos.PaymentRequest pr : request.getPayments()) {
            if (pr.getAmount() == null || pr.getAmount().compareTo(BigDecimal.ZERO) == 0) {
                continue;
            }
            Payment payment = new Payment();
            payment.setSale(sale);
            payment.setShift(paymentShift);
            payment.setStore(paymentStore(paymentShift, sale));
            payment.setMethod(normalizePaymentMethod(pr.getMethod()));
            payment.setPaymentMethod(toPaymentEnum(pr.getMethod()));
            payment.setAmount(pr.getAmount());
            payment.setStatus(Payment.PaymentStatus.COMPLETED);
            if (payClientRef != null) {
                payment.setClientRef(paymentClientRef(payClientRef, paymentIndex));
            }
            paymentIndex++;
            Payment savedPayment = paymentRepository.save(payment);
            if (savedPayment.getReferenceNumber() == null || savedPayment.getReferenceNumber().isBlank()) {
                savedPayment.setReferenceNumber(DocumentNumberUtil.paymentReference(savedPayment));
                paymentRepository.save(savedPayment);
            }
        }
        sale.setPaidAmount(sale.getPaidAmount().add(appliedAmount));
        if (sale.getShift() == null && paymentShift != null) {
            sale.setShift(paymentShift);
        }
        sale.setChangeAmount(changeAmount);
        int pointsEarnedThisPayment = 0;
        if (sale.getPaidAmount().compareTo(sale.getGrandTotal()) >= 0) {
            sale.setStatus("PAID");
            sale.setPaidAt(Instant.now());
            sale.markCompleted(sale.getPaidAt()); // the sale becomes financially complete with the payment that settles it
            if (sale.getSaleNumber() == null || sale.getSaleNumber().isBlank()) {
                sale.setSaleNumber(documentNumbers == null
                        ? DocumentNumberUtil.saleReceiptNumber(sale)
                        : documentNumbers.saleNumber(sale, () -> DocumentNumberUtil.saleReceiptNumber(sale)));
            }
            if (!sale.isStockApplied()) {
                applyStockForSale(sale);
                sale.setStockApplied(true);
            }
            // Same idempotency convention as stockApplied above — settlePoints
            // is a no-op (returns 0) if this sale already settled its points.
            if (settleLoyalty && isModuleEnabled(FeatureModuleService.CUSTOMERS_LOYALTY)) {
                pointsEarnedThisPayment = loyaltyService.settlePoints(sale);
            }
        }
        Sale saved = saleRepository.save(sale);
        var actor = userRepository.findByEmail(SecurityUtil.currentUsername()).orElse(null);
        auditService.log(actor, "SALE_PAYMENT", "Sale", String.valueOf(saved.getId()), null, saved);
        BigDecimal cashPaid = request.getPayments().stream()
                .filter(pr -> "CASH".equalsIgnoreCase(pr.getMethod()))
                .map(SaleDtos.PaymentRequest::getAmount)
                .reduce(BigDecimal.ZERO, BigDecimal::add);
        BigDecimal netCash = cashPaid.subtract(changeAmount);
        if (netCash.compareTo(BigDecimal.ZERO) > 0) {
            cashEventService.recordInternal(
                    paymentShift,
                    "SALE_CASH",
                    netCash,
                    "Cash payment",
                    saved,
                    actor);
        }
        if (closeSessionIfSettled && "PAID".equals(saved.getStatus())) {
            closeSessionIfFullySettled(saved);
        }
        SaleDtos.SaleResponse response = toResponse(saved);
        response.setPointsEarned(pointsEarnedThisPayment);
        return response;
    }

    /**
     * After a per-Sale settlement ({@link #pay}/{@link #credit}) leaves
     * {@code sale} no longer billable, closes its dining session if no
     * other billable Sale remains on it — mirrors what
     * {@link #payDiningSessionBill}/{@link #creditDiningSessionBill} already
     * do when a whole bill is settled in one shot, so paying/crediting a
     * table's orders one Sale at a time (via {@code POST /api/pos/sales/{id}/pay}
     * or {@code /credit}) still closes the session once nothing billable is
     * left on it — the next order for that table then correctly opens a NEW
     * session (see {@link DiningSessionService#getOrOpenActiveSession})
     * instead of silently rejoining an already-settled tab.
     *
     * <p>No-op if {@code sale} has no dining session, its session is
     * already CLOSED, or another billable Sale is still open on it — reuses
     * {@link DiningSessionService#billableSales} for that check, the exact
     * same rule {@link #loadPayableSessionBill} uses, so a session only
     * ever closes here under the identical condition the session-level
     * endpoints already require. Reuses {@link DiningSessionService#closeSession}
     * for the actual close — same saveAndFlush-forced optimistic-lock check
     * that path already relies on — so a concurrent session-level payment/
     * credit closing the same session at the same instant is caught here as
     * a no-op rather than a duplicate/failed close.
     */
    private void closeSessionIfFullySettled(Sale sale) {
        DiningSession session = sale.getDiningSession();
        if (session != null && "OPEN".equals(session.getStatus())) {
            List<Sale> sessionSales = saleRepository.findByDiningSessionIdOrderByIdAsc(session.getId());
            // Same "still claims the table" statuses as
            // SaleRepository#countActiveByTableIdExcluding (HOLD/IN_PROGRESS)
            // — billableSales alone only sees HOLD, so a sibling order
            // checked out into a cart (IN_PROGRESS) looked settled and the
            // session closed under it, after which that sibling's own
            // payment hit the not-OPEN guard and never freed the table.
            boolean anotherOrderStillOpen = sessionSales.stream()
                    .anyMatch(s -> !s.getId().equals(sale.getId()) && isStillOpenOrder(s));
            if (!anotherOrderStillOpen) {
                try {
                    diningSessionService.closeSession(session.getId());
                } catch (org.springframework.orm.ObjectOptimisticLockingFailureException e) {
                    // Already closed by a concurrent session-level pay/credit (or another
                    // per-Sale settlement racing this one) — nothing left to do.
                }
            }
        }
        // Also self-heals a table left OCCUPIED by an already-closed session.
        diningSessionService.freeTableIfNoOtherOpenSession(sale.getTable());
    }

    private static boolean isStillOpenOrder(Sale s) {
        return ("HOLD".equals(s.getStatus()) || "IN_PROGRESS".equals(s.getStatus()))
                && !"REJECTED".equals(s.getAcceptanceStatus());
    }

    /** One session's still-open bill, validated as payable and gathered once — shared by the single- and combined-table payment flows below. */
    private static final class SessionBillContext {
        private final DiningSession session;
        private final List<Sale> billableSales;
        /** Not final: {@link #refreshBill} rebuilds it after a reward re-prices one of {@link #billableSales}. */
        private DiningSessionDtos.OpenBill bill;

        private SessionBillContext(DiningSession session, List<Sale> billableSales, DiningSessionDtos.OpenBill bill) {
            this.session = session;
            this.billableSales = billableSales;
            this.bill = bill;
        }

        private String tableLabel() {
            return tableLabelOf(session);
        }
    }

    /**
     * Rebuilds {@code ctx.bill} from the Sales as they are NOW. A bill is
     * built before any reward is redeemed on it, and redeeming one re-prices a
     * Sale — a reward comes off before tax, so tax falls with it — so every
     * figure a payment or receipt takes from the bill (balance due, tax,
     * grand total) has to come from this rebuilt copy. Subtracting the raw
     * reward from the stale one asked the customer for more than the recorded
     * Sales added up to.
     */
    private void refreshBill(SessionBillContext ctx) {
        ctx.bill = diningSessionService.buildOpenBill(ctx.billableSales);
    }

    /** Everything taken off a bill — each ticket's own discount plus any reward — so subtotal - discount + tax = grand total. */
    private static BigDecimal billDiscount(DiningSessionDtos.OpenBill bill) {
        return ticketsDiscount(bill.getTickets());
    }

    private static BigDecimal ticketsDiscount(List<DiningSessionDtos.BillTicketSummary> tickets) {
        return tickets.stream()
                .map(DiningSessionDtos.BillTicketSummary::getDiscountAmount)
                .filter(Objects::nonNull)
                .reduce(BigDecimal.ZERO, BigDecimal::add);
    }

    private static String tableLabelOf(DiningSession session) {
        return session.getTable() == null ? ("session " + session.getId()) : session.getTable().getTableNumber();
    }

    /** The tendered payment lines for a bill payment, validated against one combined {@code balanceDue} and reduced to a per-line running balance {@link #settleBillableSales} can draw from. */
    private static final class PaymentAllocation {
        private final BigDecimal requestTotal;
        private final List<BigDecimal> remainingByLine;

        private PaymentAllocation(BigDecimal requestTotal, List<BigDecimal> remainingByLine) {
            this.requestTotal = requestTotal;
            this.remainingByLine = remainingByLine;
        }
    }

    /**
     * Loads session {@code sessionId} and validates it's actually settleable
     * right now — OPEN, no order still awaiting kitchen review, and a
     * positive balance due ("only unpaid/open bills can be selected"). Shared
     * by {@link #payDiningSessionBill}/{@link #payCombinedDiningSessionBills}
     * (cash/card payment) and {@link #creditDiningSessionBill} (debt/credit
     * conversion) so every way of closing a session's bill enforces exactly
     * the same eligibility rule — in particular, whichever one runs first
     * closes the session, and the other is rejected here rather than
     * double-settling it.
     */
    private SessionBillContext loadPayableSessionBill(Long sessionId) {
        DiningSession session = diningSessionService.requireSession(sessionId);
        String tableLabel = tableLabelOf(session);
        // pay, credit and the combined versions all start here: the table's store must be one the caller may use (AUDIT logs, ENFORCE 403)
        if (storeScope != null) {
            storeScope.authorizeTicket(session.getTable() == null || session.getTable().getStore() == null ? null : session.getTable().getStore().getId(),
                    "settle dining session " + sessionId);
        }
        if (!"OPEN".equals(session.getStatus())) {
            throw new ApiException("Table " + tableLabel + "'s bill has already been settled and closed");
        }
        List<Sale> sessionSales = saleRepository.findByDiningSessionIdOrderByIdAsc(sessionId);
        boolean pendingReview = sessionSales.stream()
                .anyMatch(sale -> "SUBMITTED".equals(sale.getAcceptanceStatus()));
        if (pendingReview) {
            throw new ApiException("Table " + tableLabel + " has a pending order — accept or reject it before settling the bill");
        }
        List<Sale> billableSales = diningSessionService.billableSales(sessionSales);
        DiningSessionDtos.OpenBill bill = diningSessionService.buildOpenBill(sessionSales);
        if (billableSales.isEmpty() || bill.getBalanceDue().compareTo(BigDecimal.ZERO) <= 0) {
            throw new ApiException("Table " + tableLabel + "'s bill has already been settled");
        }
        return new SessionBillContext(session, billableSales, bill);
    }

    /** Validates the tendered lines cover {@code balanceDue} exactly-or-more with non-cash never exceeding it — same rule {@link #pay} enforces per Sale, applied here to a whole bill's (or several bills' combined) total. */
    private PaymentAllocation validateBillPayment(List<SaleDtos.PaymentRequest> paymentLines, BigDecimal balanceDue) {
        BigDecimal requestTotal = BigDecimal.ZERO;
        BigDecimal nonCashTotal = BigDecimal.ZERO;
        List<BigDecimal> remainingByLine = new java.util.ArrayList<>();
        for (SaleDtos.PaymentRequest pr : paymentLines) {
            BigDecimal amount = pr.getAmount() == null ? BigDecimal.ZERO : pr.getAmount();
            if (amount.compareTo(BigDecimal.ZERO) <= 0) {
                throw new ApiException("Payment amount must be greater than zero");
            }
            requestTotal = requestTotal.add(amount);
            if (!"CASH".equals(normalizePaymentMethod(pr.getMethod()))) {
                nonCashTotal = nonCashTotal.add(amount);
            }
            remainingByLine.add(amount);
        }
        if (requestTotal.compareTo(balanceDue) < 0) {
            throw new ApiException("Payment does not cover the full balance due of " + balanceDue);
        }
        if (nonCashTotal.compareTo(balanceDue) > 0) {
            throw new ApiException("Non-cash payment cannot exceed the balance due");
        }
        return new PaymentAllocation(requestTotal, remainingByLine);
    }

    /** What redeeming a reward against a whole bill resolved to — folded into the receipt by the two bill-payment endpoints below. */
    private static final class BillRewardApplication {
        private final BigDecimal discountAmount;
        private final String rewardName;
        private final int pointsRedeemed;

        private BillRewardApplication(BigDecimal discountAmount, String rewardName, int pointsRedeemed) {
            this.discountAmount = discountAmount;
            this.rewardName = rewardName;
            this.pointsRedeemed = pointsRedeemed;
        }

        private static final BillRewardApplication NONE = new BillRewardApplication(BigDecimal.ZERO, null, 0);
    }

    /**
     * Resolves which customer this bill's loyalty activity belongs to
     * (needed whether or not a reward is being redeemed — a customer with
     * no redemption still earns points, see {@link #payDiningSessionBill}),
     * then — if {@code rewardId} is non-null — redeems it against the whole
     * bill and folds the resulting discount into one "anchor" Sale's own
     * totals so {@link #settleBillableSales}'s per-Sale balance accounting
     * (which reads each Sale's own {@code grandTotal} fresh) stays correct;
     * the combined {@code balanceDue} the caller validates payment against
     * must be reduced by this same amount.
     *
     * <p>Customer resolution mirrors {@link #creditDiningSessionBill}'s
     * exact convention: prefer {@code explicitCustomerId} if given,
     * otherwise fall back to whichever billable Sale already has one. An
     * explicit selection is a deliberate staff choice for this specific
     * payment, so it REASSIGNS every Sale in the bill to that customer —
     * even one that already carries a different customer from whenever it
     * was created (e.g. two different tables, each already on their own
     * customer, combined under one payment settled by a third customer who
     * showed up to pay for both). Without an explicit selection, resolution
     * only fills in Sales with no customer at all and still errors on a
     * genuine conflict between two already-attached customers. Either way,
     * every billable Sale ends up on the resolved customer so each one
     * earns points on its own total via {@link #settleBillableSales}'s
     * existing per-Sale {@link #pay} reuse — a customer attached to only
     * one of several orders would otherwise undercount how much this whole
     * bill actually earned.
     *
     * <p>The reward's own currency amount is capped at the anchor Sale's
     * subtotal (can't discount a single order below zero) — a PERCENT
     * reward is resolved against the whole bill's combined subtotal
     * first, same intent as a cart-level "10% off the table" discount,
     * then only clamped if that happens to exceed what one Sale alone can
     * absorb.
     */
    private BillRewardApplication applyRewardAcrossBill(List<Sale> billableSales, Long rewardId, Long explicitCustomerId, List<String> approvalTokens) {
        Customer customer = null;
        if (explicitCustomerId != null) {
            customer = customerRepository.findById(explicitCustomerId)
                    .orElseThrow(() -> new ApiException("Customer not found"));
        } else {
            for (Sale sale : billableSales) {
                if (sale.getCustomer() != null) {
                    customer = sale.getCustomer();
                    break;
                }
            }
        }
        if (customer != null) {
            for (Sale sale : billableSales) {
                boolean alreadyThisCustomer = sale.getCustomer() != null
                        && Objects.equals(sale.getCustomer().getId(), customer.getId());
                if (alreadyThisCustomer) {
                    continue;
                }
                if (sale.getCustomer() == null || explicitCustomerId != null) {
                    sale.setCustomer(customer);
                    saleRepository.save(sale);
                } else {
                    throw new ApiException("Order " + sale.getSaleNumber()
                            + " is already linked to a different customer — cannot apply "
                            + customer.getNameEn() + "'s reward to this bill");
                }
            }
        }

        if (rewardId == null) {
            return BillRewardApplication.NONE;
        }
        if (customer == null) {
            throw new ApiException("A customer is required to redeem a reward on this bill");
        }

        Sale anchor = billableSales.stream()
                .max(java.util.Comparator.comparing(Sale::getSubtotal))
                .orElseThrow(() -> new ApiException("Nothing to redeem this reward against"));
        BigDecimal billSubtotal = billableSales.stream()
                .map(Sale::getSubtotal).reduce(BigDecimal.ZERO, BigDecimal::add);

        BigDecimal discount = loyaltyService.applyReward(anchor, rewardId, billSubtotal);
        // Clamp AFTER applyReward so pointsRedeemed/redeemedReward are still
        // set from the reward's real cost — only the currency amount folded
        // into the anchor's own totals is capped, at what it can still absorb.
        discount = discount.min(saleDiscountCapacity(anchor));
        if (policyGate != null) {
            policyGate.requireDiscount(discount, billSubtotal, approvalTokens, storeIdOf(anchor), anchor.getId(), "reward on a table bill");
        }

        // Re-priced through TaxCalculator so the anchor's tax, grand total and
        // discount move together: a reward comes off the price BEFORE tax, so
        // it saves tax as well, and the caller must ask the customer for the
        // re-priced bill, not the old bill minus the raw reward.
        repriceWithDiscount(anchor, safeAmount(anchor.getDiscountAmount()).add(discount));

        return new BillRewardApplication(discount, anchor.getRedeemedReward().getNameEn(), anchor.getPointsRedeemed());
    }

    /**
     * Read-only preview of what paying these sessions' bills costs when {@code
     * request.redeemedRewardId} is redeemed — same rules as {@link
     * #applyRewardAcrossBill} (the reward lands on the largest Sale, is capped
     * at what that Sale can still absorb, and is priced through {@link
     * TaxCalculator}), but nothing is attached, re-priced or saved.
     */
    @Transactional(readOnly = true)
    public DiningSessionDtos.BillPreviewResponse previewBill(DiningSessionDtos.BillPreviewRequest request) {
        List<SessionBillContext> contexts = request.getSessionIds().stream().map(this::loadPayableSessionBill).toList();
        BigDecimal subtotal = BigDecimal.ZERO;
        BigDecimal discount = BigDecimal.ZERO;
        BigDecimal tax = BigDecimal.ZERO;
        BigDecimal grandTotal = BigDecimal.ZERO;
        BigDecimal balanceDue = BigDecimal.ZERO;
        BigDecimal rewardAmount = BigDecimal.ZERO;
        for (SessionBillContext ctx : contexts) {
            subtotal = subtotal.add(ctx.bill.getSubtotal());
            discount = discount.add(billDiscount(ctx.bill));
            tax = tax.add(ctx.bill.getTaxAmount());
            grandTotal = grandTotal.add(ctx.bill.getGrandTotal());
            balanceDue = balanceDue.add(ctx.bill.getBalanceDue());
        }

        if (request.getRedeemedRewardId() != null) {
            List<Sale> billableSales = contexts.stream().flatMap(ctx -> ctx.billableSales.stream()).toList();
            Sale anchor = billableSales.stream()
                    .max(java.util.Comparator.comparing(Sale::getSubtotal))
                    .orElseThrow(() -> new ApiException("Nothing to redeem this reward against"));
            BigDecimal billSubtotal = billableSales.stream()
                    .map(Sale::getSubtotal).reduce(BigDecimal.ZERO, BigDecimal::add);
            BigDecimal reward = loyaltyService.rewardValue(request.getRedeemedRewardId(), billSubtotal)
                    .min(saleDiscountCapacity(anchor));

            BigDecimal newDiscount = safeAmount(anchor.getDiscountAmount()).add(reward);
            boolean inclusive = TaxCalculator.TaxContext.resolve(businessSettingsRepository).inclusive();
            BigDecimal newTax = TaxCalculator.computeLineTaxes(anchor.getLines(), newDiscount, inclusive).stream()
                    .map(TaxCalculator.LineTax::tax).reduce(BigDecimal.ZERO, BigDecimal::add);
            BigDecimal newTaxable = safeAmount(anchor.getSubtotal()).subtract(newDiscount);
            BigDecimal newGrand = (inclusive ? newTaxable : newTaxable.add(newTax))
                    .add(safeAmount(anchor.getDeliveryCharge())).add(safeAmount(anchor.getOtherCharge()));
            BigDecimal saved = safeAmount(anchor.getGrandTotal()).subtract(newGrand);

            rewardAmount = reward;
            discount = discount.add(reward);
            tax = tax.subtract(safeAmount(anchor.getTaxAmount())).add(newTax);
            grandTotal = grandTotal.subtract(saved);
            balanceDue = balanceDue.subtract(saved);
        }

        DiningSessionDtos.BillPreviewResponse response = new DiningSessionDtos.BillPreviewResponse();
        response.setSubtotal(subtotal);
        response.setDiscountAmount(discount);
        response.setRewardAmount(rewardAmount);
        response.setTaxAmount(tax);
        response.setGrandTotal(grandTotal);
        response.setBalanceDue(balanceDue);
        return response;
    }

    /** How much more discount a Sale can still absorb — its subtotal less what has already been taken off. */
    private BigDecimal saleDiscountCapacity(Sale sale) {
        return safeAmount(sale.getSubtotal()).subtract(safeAmount(sale.getDiscountAmount())).max(BigDecimal.ZERO);
    }

    /** Re-derives a Sale's tax and totals for {@code totalDiscount}, from its lines' frozen tax rates. */
    private void repriceWithDiscount(Sale sale, BigDecimal totalDiscount) {
        boolean inclusive = TaxCalculator.TaxContext.resolve(businessSettingsRepository).inclusive();
        BigDecimal taxable = safeAmount(sale.getSubtotal()).subtract(totalDiscount);
        BigDecimal tax = TaxCalculator.applyLineTaxes(sale.getLines(), totalDiscount, inclusive);
        BigDecimal grandTotal = (inclusive ? taxable : taxable.add(tax))
                .add(safeAmount(sale.getDeliveryCharge())).add(safeAmount(sale.getOtherCharge()));
        sale.setDiscountAmount(totalDiscount);
        sale.setTaxAmount(tax);
        sale.setTaxRate(TaxCalculator.blendedTaxRate(taxable, tax));
        sale.setGrandTotal(grandTotal);
        sale.setTotalAmount(grandTotal);
        saleRepository.save(sale);
    }

    /** Whichever billable Sale's customer, after {@link #applyRewardAcrossBill} has had a chance to attach/reassign one — re-fetched fresh (not trusting the possibly-stale in-memory Sale) so the receipt shows the true final balance/name. Null if the bill has no customer at all — a table sale never requires one. */
    private Customer resolveBillCustomer(List<Sale> billableSales) {
        for (Sale sale : billableSales) {
            if (sale.getCustomer() != null) {
                return customerRepository.findById(sale.getCustomer().getId()).orElse(null);
            }
        }
        return null;
    }

    private Integer resolveBillCustomerLoyaltyPoints(List<Sale> billableSales) {
        Customer customer = resolveBillCustomer(billableSales);
        return customer == null ? null : customer.getLoyaltyPoints();
    }

    /** paidSaleIds plus the total points earned across them — {@link #settleBillableSales}'s result. */
    private static final class SettlementResult {
        private final List<Long> saleIds;
        private final int pointsEarned;

        private SettlementResult(List<Long> saleIds, int pointsEarned) {
            this.saleIds = saleIds;
            this.pointsEarned = pointsEarned;
        }
    }

    /**
     * Settles every Sale in {@code billableSales} via {@link #pay} — same
     * shift resolution, stock deduction, audit log, cash-drawer event, and
     * payment-method handling as a normal single-sale payment; nothing
     * about how a payment is recorded changes. Each Sale draws from
     * {@code remainingByLine} (a shared, mutated-in-place running balance
     * per tendered line) up to its own remaining balance and no further —
     * so no single Sale ever records a change amount — which is what lets
     * this same method serve one table's bill or several tables' combined
     * bill identically: the caller just decides what's in
     * {@code billableSales} and what pool of lines to draw from.
     *
     * @param settleLoyalty forwarded to {@link #pay}'s same-named parameter
     * for every Sale settled here — see that parameter's doc comment.
     */
    private static String paymentClientRef(String baseRef, int index) {
        if (baseRef == null) {
            return null;
        }
        if (index == 0) {
            return baseRef.length() > 64 ? baseRef.substring(0, 64) : baseRef;
        }
        String suffix = "#" + index;
        int maxBase = 64 - suffix.length();
        String prefix = baseRef.length() > maxBase ? baseRef.substring(0, maxBase) : baseRef;
        return prefix + suffix;
    }

    private SettlementResult settleBillableSales(List<Sale> billableSales, List<SaleDtos.PaymentRequest> paymentLines,
            List<BigDecimal> remainingByLine, boolean settleLoyalty, String baseClientRef) {
        List<Long> paidSaleIds = new java.util.ArrayList<>();
        int totalPointsEarned = 0;
        for (Sale sale : billableSales) {
            BigDecimal saleBalance = sale.getGrandTotal().subtract(sale.getPaidAmount());
            if (saleBalance.compareTo(BigDecimal.ZERO) <= 0) {
                continue;
            }
            List<SaleDtos.PaymentRequest> saleLines = new java.util.ArrayList<>();
            BigDecimal need = saleBalance;
            for (int i = 0; i < paymentLines.size() && need.compareTo(BigDecimal.ZERO) > 0; i++) {
                BigDecimal available = remainingByLine.get(i);
                if (available.compareTo(BigDecimal.ZERO) <= 0) {
                    continue;
                }
                BigDecimal take = need.min(available);
                SaleDtos.PaymentRequest saleLine = new SaleDtos.PaymentRequest();
                saleLine.setMethod(paymentLines.get(i).getMethod());
                saleLine.setAmount(take);
                saleLines.add(saleLine);
                remainingByLine.set(i, available.subtract(take));
                need = need.subtract(take);
            }
            SaleDtos.PayRequest saleRequest = new SaleDtos.PayRequest();
            saleRequest.setPayments(saleLines);
            saleRequest.setClientRef(baseClientRef);
            // closeSessionIfSettled=false — the caller (payDiningSessionBill/
            // payCombinedDiningSessionBills) closes the session itself exactly
            // once after this whole loop finishes; see that flag's doc comment.
            // This reuses pay()'s own settlePoints() call unchanged — same
            // pointsApplied guard, same per-Sale earn — so a bill spanning
            // several Sales earns correctly on each one's own total, not
            // just whichever Sale happens to carry a redeemed reward.
            SaleDtos.SaleResponse paid = pay(sale.getId(), saleRequest, false, settleLoyalty);
            paidSaleIds.add(sale.getId());
            totalPointsEarned += paid.getPointsEarned();
        }
        return new SettlementResult(paidSaleIds, totalPointsEarned);
    }

    /** A dining bill's number: the table's store's own next bill number when the store has a prefix, else today's BILL-<year>-<session id>. */
    private String billNumberOf(DiningSession session) {
        String own = documentNumbers == null ? null : documentNumbers.next(storeIdOfSession(session), DocumentNumberService.Type.BILL);
        return own != null ? own : DocumentNumberUtil.billNumber(session);
    }

    /** A combined bill's number: from the store of the lowest-id table it covers (its anchor), else today's CBILL-<year>-<anchor id>. */
    private String combinedBillNumberOf(List<SessionBillContext> contexts) {
        SessionBillContext anchor = contexts.stream().min(java.util.Comparator.comparing(c -> c.session.getId())).orElseThrow();
        String own = documentNumbers == null ? null
                : documentNumbers.next(storeIdOfSession(anchor.session), DocumentNumberService.Type.COMBINED_BILL);
        return own != null ? own : DocumentNumberUtil.combinedBillNumber(anchor.session.getId(), anchor.session.getCreatedAt());
    }

    private static Long storeIdOfSession(DiningSession session) {
        return session.getTable() == null || session.getTable().getStore() == null ? null : session.getTable().getStore().getId();
    }

    /**
     * Persists {@code billNumber} onto every Sale in {@code saleIds} — called
     * right after {@link #settleBillableSales} pays them, so a session bill's
     * printed number (otherwise only ever computed on the fly for that one
     * response — see {@link #payDiningSessionBill}/{@link #payCombinedDiningSessionBills})
     * stays look-up-able afterward: searching Receipts for e.g.
     * "BILL-2026-00001" finds every Sale it covered, not just whichever one
     * a cashier happens to remember the id of. Re-fetches each Sale rather
     * than reusing the in-memory instance from {@code billableSales} because
     * {@link #pay} already saved a fresher copy (paidAmount/status/etc.) by
     * this point.
     */
    private void stampBillNumber(List<Long> saleIds, String billNumber) {
        if (billNumber == null) {
            return;
        }
        for (Long saleId : saleIds) {
            saleRepository.findById(saleId).ifPresent(sale -> {
                sale.setBillNumber(billNumber);
                saleRepository.save(sale);
            });
        }
    }

    private void stampCombinedBillNumber(List<Long> saleIds, String combinedBillNumber) {
        if (combinedBillNumber == null) {
            return;
        }
        for (Long saleId : saleIds) {
            saleRepository.findById(saleId).ifPresent(sale -> {
                sale.setCombinedBillNumber(combinedBillNumber);
                saleRepository.save(sale);
            });
        }
    }

    private List<DiningSessionDtos.BillPaymentLine> toBillPaymentLines(List<SaleDtos.PaymentRequest> paymentLines) {
        return paymentLines.stream().map(pr -> {
            DiningSessionDtos.BillPaymentLine line = new DiningSessionDtos.BillPaymentLine();
            line.setMethod(normalizePaymentMethod(pr.getMethod()));
            line.setAmount(pr.getAmount());
            return line;
        }).toList();
    }

    /**
     * Pays a table's whole open dining-session bill in one shot — "Table 5
     * has Order 101/102/103, one payment settles all of them and closes the
     * tab." The whole settlement is one atomic unit: either every billable
     * Sale on the session ends up PAID and the session CLOSED, or nothing
     * does. See {@link #settleBillableSales} for exactly how tendered
     * amounts are applied per Sale, and {@link #payCombinedDiningSessionBills}
     * for the same flow across several tables at once.
     *
     * <p>Requires the tendered total to cover the bill's entire
     * {@code balanceDue} — this endpoint is deliberately all-or-nothing
     * ("one completed payment closes the bill"); a partial payment against
     * a single order still goes through {@link #pay} directly. Any excess
     * (e.g. cash tendered above the bill total) is reported as the
     * bill-level {@code changeAmount} on the receipt instead.
     *
     * <p>Double-payment safety: the session must be OPEN when this starts
     * (a CLOSED session — already paid — is rejected outright), and the
     * final {@link DiningSessionService#closeSession} write is guarded by
     * {@link DiningSession#getVersion()} optimistic locking, so two
     * concurrent attempts to pay the same bill can't both succeed — the
     * loser gets a clean "already paid" error instead of double-charging.
     */
    @Transactional
    public DiningSessionDtos.BillReceiptResponse payDiningSessionBill(Long sessionId, SaleDtos.PayRequest request) {
        if (request == null || request.getPayments() == null || request.getPayments().isEmpty()) {
            throw new ApiException("At least one payment is required");
        }

        SessionBillContext ctx = loadPayableSessionBill(sessionId);
        BillRewardApplication reward = applyRewardAcrossBill(
                ctx.billableSales, request.getRedeemedRewardId(), request.getCustomerId(), request.getApprovalTokens());
        refreshBill(ctx);
        BigDecimal balanceDue = ctx.bill.getBalanceDue();
        PaymentAllocation allocation = validateBillPayment(request.getPayments(), balanceDue);
        SettlementResult settlement = settleBillableSales(
                ctx.billableSales, request.getPayments(), allocation.remainingByLine, true, trimToNull(request.getClientRef()));
        String billNumber = billNumberOf(ctx.session);
        stampBillNumber(settlement.saleIds, billNumber);

        try {
            diningSessionService.closeSession(sessionId);
        } catch (org.springframework.orm.ObjectOptimisticLockingFailureException e) {
            throw new ApiException("This bill was already paid");
        }

        DiningSessionDtos.BillReceiptResponse receipt = new DiningSessionDtos.BillReceiptResponse();
        receipt.setBillNumber(billNumber);
        receipt.setSessionId(ctx.session.getId());
        receipt.setTableId(ctx.session.getTable() == null ? null : ctx.session.getTable().getId());
        receipt.setTableNumber(ctx.session.getTable() == null ? null : ctx.session.getTable().getTableNumber());
        receipt.setSaleIds(settlement.saleIds);
        receipt.setItems(ctx.bill.getItems());
        receipt.setTickets(ctx.bill.getTickets());
        receipt.setSubtotal(ctx.bill.getSubtotal());
        receipt.setTaxAmount(ctx.bill.getTaxAmount());
        receipt.setDiscountAmount(billDiscount(ctx.bill));
        receipt.setGrandTotal(ctx.bill.getGrandTotal());
        receipt.setAmountPaid(balanceDue);
        receipt.setChangeAmount(allocation.requestTotal.subtract(balanceDue));
        receipt.setCurrency(ctx.bill.getCurrency());
        receipt.setPaidAt(Instant.now().toString());
        receipt.setPayments(toBillPaymentLines(request.getPayments()));
        receipt.setRedeemedRewardName(reward.rewardName);
        receipt.setPointsRedeemed(reward.pointsRedeemed);
        receipt.setPointsEarned(settlement.pointsEarned);
        Customer billCustomer = resolveBillCustomer(ctx.billableSales);
        receipt.setCustomerLoyaltyPoints(billCustomer == null ? null : billCustomer.getLoyaltyPoints());
        receipt.setCustomerId(billCustomer == null ? null : billCustomer.getId());
        receipt.setCustomerName(billCustomer == null ? null : billCustomer.getNameEn());
        return receipt;
    }

    /**
     * Pays several tables' open bills together — "Table 5, 6, 8, and 10 all
     * settle under one combined payment." Never merges the underlying
     * tables: every {@link DiningSession}/Sale stays its own row — this
     * just applies {@link #settleBillableSales} across every selected
     * table's billable Sales at once, drawing from one shared pool of
     * tendered payment lines instead of one pool per table, so "one
     * combined total, one payment" is literally one allocation pass, not N
     * separate ones. Each table's own items/subtotal/order ids stay broken
     * out in the returned receipt's {@link DiningSessionDtos.TableBillSection}
     * list so it always clearly identifies which tables were included and
     * what each one owed — the receipt never flattens them into one
     * anonymous line list.
     *
     * <p>Same all-or-nothing contract as {@link #payDiningSessionBill}, just
     * spanning every selected session: every table must be OPEN with
     * something owed and no order still awaiting kitchen review (a table
     * that fails this — including one whose bill someone already paid —
     * fails the *whole* request before anything is charged; see
     * {@link #loadPayableSessionBill}), the tendered total must cover the
     * combined balance due across every table, and either every selected
     * session ends up CLOSED with every one of its Sales PAID, or — on any
     * failure, including a concurrent double-payment race on any single
     * table — none of them do: this is one {@code @Transactional} boundary,
     * so a failure closing table 8's session rolls back tables 5 and 6's
     * payments too.
     */
    @Transactional
    public DiningSessionDtos.CombinedBillReceiptResponse payCombinedDiningSessionBills(
            DiningSessionDtos.CombinedBillPayRequest request) {
        if (request == null || request.getSessionIds() == null || request.getSessionIds().isEmpty()) {
            throw new ApiException("Select at least one table's bill to pay");
        }
        if (request.getPayments() == null || request.getPayments().isEmpty()) {
            throw new ApiException("At least one payment is required");
        }
        List<Long> sessionIds = request.getSessionIds();
        if (sessionIds.stream().distinct().count() != sessionIds.size()) {
            throw new ApiException("The same table was selected more than once");
        }

        List<SessionBillContext> contexts = sessionIds.stream().map(this::loadPayableSessionBill).toList();
        List<Sale> allBillableSales = contexts.stream().flatMap(ctx -> ctx.billableSales.stream()).toList();

        // BusinessSettings#loyaltyCombinedRedeemEnabled: a combined
        // multi-table payment can be switched fully loyalty-blind — no
        // customer attach/reassign, no redemption, no points earned — even
        // for a Sale that already carries a customer from whenever it was
        // created. Single-table payment (payDiningSessionBill) never
        // consults this and always behaves as before.
        boolean combinedLoyaltyEnabled = loyaltyService.isCombinedRedeemEnabled();
        BillRewardApplication reward = combinedLoyaltyEnabled
                ? applyRewardAcrossBill(allBillableSales, request.getRedeemedRewardId(), request.getCustomerId(), request.getApprovalTokens())
                : BillRewardApplication.NONE;
        contexts.forEach(this::refreshBill);
        BigDecimal balanceDue = contexts.stream()
                .map(ctx -> ctx.bill.getBalanceDue())
                .reduce(BigDecimal.ZERO, BigDecimal::add);
        PaymentAllocation allocation = validateBillPayment(request.getPayments(), balanceDue);

        SettlementResult settlement = settleBillableSales(
                allBillableSales, request.getPayments(), allocation.remainingByLine, combinedLoyaltyEnabled,
                trimToNull(request.getClientRef()));
        List<Long> paidSaleIds = settlement.saleIds;
        java.util.Set<Long> paidSaleIdSet = new java.util.HashSet<>(paidSaleIds);

        for (SessionBillContext ctx : contexts) {
            try {
                diningSessionService.closeSession(ctx.session.getId());
            } catch (org.springframework.orm.ObjectOptimisticLockingFailureException e) {
                throw new ApiException("Table " + ctx.tableLabel() + "'s bill was already paid");
            }
        }

        String combinedBillNumber = combinedBillNumberOf(contexts);
        // Every Sale across every table this combined payment covers shares
        // this one number, distinct from each table's own billNumber below
        // — see Sale.combinedBillNumber's doc comment. Without this, the
        // number printed on the guest's receipt was never actually saved
        // anywhere, so it could never be found or reprinted afterward.
        stampCombinedBillNumber(paidSaleIds, combinedBillNumber);

        List<DiningSessionDtos.TableBillSection> tableSections = contexts.stream().map(ctx -> {
            String tableBillNumber = billNumberOf(ctx.session);
            List<Long> tableSaleIds = ctx.billableSales.stream().map(Sale::getId).filter(paidSaleIdSet::contains).toList();
            stampBillNumber(tableSaleIds, tableBillNumber);

            DiningSessionDtos.TableBillSection section = new DiningSessionDtos.TableBillSection();
            section.setSessionId(ctx.session.getId());
            section.setTableId(ctx.session.getTable() == null ? null : ctx.session.getTable().getId());
            section.setTableNumber(ctx.session.getTable() == null ? null : ctx.session.getTable().getTableNumber());
            section.setBillNumber(tableBillNumber);
            section.setSaleIds(tableSaleIds);
            section.setItems(ctx.bill.getItems());
            section.setTickets(ctx.bill.getTickets());
            section.setSubtotal(ctx.bill.getSubtotal());
            section.setTaxAmount(ctx.bill.getTaxAmount());
            section.setGrandTotal(ctx.bill.getGrandTotal());
            return section;
        }).toList();

        DiningSessionDtos.CombinedBillReceiptResponse receipt = new DiningSessionDtos.CombinedBillReceiptResponse();
        receipt.setCombinedBillNumber(combinedBillNumber);
        receipt.setTables(tableSections);
        receipt.setSubtotal(contexts.stream().map(ctx -> ctx.bill.getSubtotal()).reduce(BigDecimal.ZERO, BigDecimal::add));
        receipt.setTaxAmount(contexts.stream().map(ctx -> ctx.bill.getTaxAmount()).reduce(BigDecimal.ZERO, BigDecimal::add));
        receipt.setDiscountAmount(contexts.stream().map(ctx -> billDiscount(ctx.bill)).reduce(BigDecimal.ZERO, BigDecimal::add));
        receipt.setGrandTotal(contexts.stream().map(ctx -> ctx.bill.getGrandTotal()).reduce(BigDecimal.ZERO, BigDecimal::add));
        receipt.setAmountPaid(balanceDue);
        receipt.setChangeAmount(allocation.requestTotal.subtract(balanceDue));
        receipt.setCurrency(contexts.get(0).bill.getCurrency());
        receipt.setPaidAt(Instant.now().toString());
        receipt.setPayments(toBillPaymentLines(request.getPayments()));
        receipt.setRedeemedRewardName(reward.rewardName);
        receipt.setPointsRedeemed(reward.pointsRedeemed);
        receipt.setPointsEarned(settlement.pointsEarned);
        Customer combinedBillCustomer =
                combinedLoyaltyEnabled ? resolveBillCustomer(allBillableSales) : null;
        receipt.setCustomerLoyaltyPoints(
                combinedBillCustomer == null ? null : combinedBillCustomer.getLoyaltyPoints());
        receipt.setCustomerId(combinedBillCustomer == null ? null : combinedBillCustomer.getId());
        receipt.setCustomerName(combinedBillCustomer == null ? null : combinedBillCustomer.getNameEn());
        return receipt;
    }

    /**
     * Converts a table's whole open dining-session bill to customer
     * debt/credit in one shot and closes the session — the debt-path
     * counterpart to {@link #payDiningSessionBill}: "Table 5 has Order
     * 101/102/103, the guest leaves without paying, the whole tab becomes
     * one customer's debt instead of a cash settlement." Reuses
     * {@link #credit} per underlying Sale exactly the way
     * {@link #settleBillableSales} reuses {@link #pay} per Sale — same
     * credit-limit enforcement, stock deduction, customer balance/ledger
     * update, and audit log as crediting a single sale, just applied to
     * every billable order on the session's tab.
     *
     * <p>Eligibility is exactly {@link #loadPayableSessionBill}'s rule
     * (OPEN, no order still awaiting kitchen review, positive balance due) —
     * the same gate {@link #payDiningSessionBill} uses — so a session
     * already closed by either a payment or an earlier credit conversion is
     * rejected here rather than being settled twice.
     *
     * <p>Every billable Sale must end up linked to the same customer the
     * debt is recorded against: a Sale with no customer yet is assigned
     * {@code request.getCustomerId()}; one already linked to a different
     * customer fails the whole request before anything is credited, so debt
     * is never silently reassigned away from whoever actually ordered it.
     *
     * <p>Double-conversion safety mirrors {@link #payDiningSessionBill}: the
     * final {@link DiningSessionService#closeSession} write is guarded by
     * {@link DiningSession#getVersion()} optimistic locking, so a concurrent
     * second attempt (credit or payment) to close the same session can't
     * both succeed.
     */
    @Transactional
    public DiningSessionDtos.CreditReceiptResponse creditDiningSessionBill(Long sessionId,
            DiningSessionDtos.SessionCreditRequest request) {
        if (request == null || request.getCustomerId() == null) {
            throw new ApiException("A customer is required to convert a bill to credit");
        }
        Customer customer = customerRepository.findById(request.getCustomerId())
                .orElseThrow(() -> new ApiException("Customer not found"));

        SessionBillContext ctx = loadPayableSessionBill(sessionId);

        for (Sale sale : ctx.billableSales) {
            if (sale.getCustomer() == null) {
                sale.setCustomer(customer);
                saleRepository.save(sale);
            } else if (!Objects.equals(sale.getCustomer().getId(), customer.getId())) {
                throw new ApiException("Order " + sale.getSaleNumber()
                        + " is already linked to a different customer — cannot convert this bill to "
                        + customer.getNameEn() + "'s credit");
            }
        }

        SaleDtos.CreditRequest creditRequest = new SaleDtos.CreditRequest();
        creditRequest.setDueDate(request.getDueDate());
        creditRequest.setExpiresAt(request.getExpiresAt());
        creditRequest.setNotes(request.getNotes());

        List<Long> creditedSaleIds = new ArrayList<>();
        String dueAt = null;
        for (Sale sale : ctx.billableSales) {
            // closeSessionIfSettled=false — this method closes the session itself
            // exactly once after crediting every billable Sale on it, below.
            SaleDtos.SaleResponse credited = credit(sale.getId(), creditRequest, false);
            creditedSaleIds.add(sale.getId());
            if (dueAt == null) {
                dueAt = credited.getCreditDueAt();
            }
        }

        try {
            diningSessionService.closeSession(sessionId);
        } catch (org.springframework.orm.ObjectOptimisticLockingFailureException e) {
            throw new ApiException("This bill was already settled");
        }

        DiningSessionDtos.CreditReceiptResponse receipt = new DiningSessionDtos.CreditReceiptResponse();
        receipt.setBillNumber(billNumberOf(ctx.session));
        receipt.setSessionId(ctx.session.getId());
        receipt.setTableId(ctx.session.getTable() == null ? null : ctx.session.getTable().getId());
        receipt.setTableNumber(ctx.session.getTable() == null ? null : ctx.session.getTable().getTableNumber());
        receipt.setSaleIds(creditedSaleIds);
        receipt.setItems(ctx.bill.getItems());
        receipt.setTickets(ctx.bill.getTickets());
        receipt.setSubtotal(ctx.bill.getSubtotal());
        receipt.setTaxAmount(ctx.bill.getTaxAmount());
        receipt.setGrandTotal(ctx.bill.getGrandTotal());
        receipt.setCustomerId(customer.getId());
        receipt.setCustomerName(customer.getNameEn());
        receipt.setCreditAmount(ctx.bill.getBalanceDue());
        receipt.setDueAt(dueAt);
        receipt.setCurrency(ctx.bill.getCurrency());
        receipt.setCreditedAt(Instant.now().toString());
        return receipt;
    }

    /**
     * Converts several tables' open bills to ONE customer's combined debt —
     * the combined-bill counterpart of {@link #creditDiningSessionBill},
     * same relationship {@link #payCombinedDiningSessionBills} has to
     * {@link #payDiningSessionBill}. Never merges the underlying
     * tables/Sales (each stays its own row, its own {@code billNumber}),
     * just credits every selected table's billable Sales to the same
     * customer under one shared {@code combinedBillNumber} in one
     * transaction — either every selected table ends up CLOSED and credited,
     * or (e.g. a concurrent double-settlement) none of them do. The chosen
     * customer overrides whichever customer each Sale already carried.
     *
     * <p>A customer is always required — unlike the cash/card combined
     * path, {@code loyaltyCombinedRedeemEnabled} never makes this optional,
     * since credit must always be owed by someone. That setting only
     * governs whether repaying this combined credit later earns loyalty
     * points (see {@code LoyaltyService#earnOnCreditRepayment}, gated in
     * {@link #repayCreditSale} on {@link Sale#getCombinedBillNumber()} being
     * set here) — no reward can be redeemed at conversion time either way,
     * same as the single-table credit path.
     */
    @Transactional
    public DiningSessionDtos.CombinedBillCreditReceiptResponse creditCombinedDiningSessionBills(
            DiningSessionDtos.CombinedBillCreditRequest request) {
        if (request == null || request.getSessionIds() == null || request.getSessionIds().isEmpty()) {
            throw new ApiException("Select at least one table's bill to credit");
        }
        if (request.getCustomerId() == null) {
            throw new ApiException("A customer is required to convert a bill to credit");
        }
        List<Long> sessionIds = request.getSessionIds();
        if (sessionIds.stream().distinct().count() != sessionIds.size()) {
            throw new ApiException("The same table was selected more than once");
        }
        Customer customer = customerRepository.findById(request.getCustomerId())
                .orElseThrow(() -> new ApiException("Customer not found"));

        List<SessionBillContext> contexts = sessionIds.stream().map(this::loadPayableSessionBill).toList();
        List<Sale> allBillableSales = contexts.stream().flatMap(ctx -> ctx.billableSales.stream()).toList();

        // The customer is always an explicit staff choice here (mandatory in
        // the request), so it REASSIGNS every Sale to that customer — even
        // one that already carries a different customer from whenever its
        // table's order was created (e.g. table A on customer A, table B on
        // customer B, but customer C is the one actually taking the combined
        // credit). Same override rule as applyRewardAcrossBill's explicit
        // customerId; only single-table creditDiningSessionBill keeps the
        // stricter "never silently reassign" conflict check.
        for (Sale sale : allBillableSales) {
            if (sale.getCustomer() == null
                    || !Objects.equals(sale.getCustomer().getId(), customer.getId())) {
                sale.setCustomer(customer);
                saleRepository.save(sale);
            }
        }

        SaleDtos.CreditRequest creditRequest = new SaleDtos.CreditRequest();
        creditRequest.setDueDate(request.getDueDate());
        creditRequest.setExpiresAt(request.getExpiresAt());
        creditRequest.setNotes(request.getNotes());

        List<Long> creditedSaleIds = new ArrayList<>();
        String dueAt = null;
        for (Sale sale : allBillableSales) {
            // closeSessionIfSettled=false — this method closes every
            // selected session itself exactly once below, same reasoning as
            // creditDiningSessionBill's identical call.
            SaleDtos.SaleResponse credited = credit(sale.getId(), creditRequest, false);
            creditedSaleIds.add(sale.getId());
            if (dueAt == null) {
                dueAt = credited.getCreditDueAt();
            }
        }

        for (SessionBillContext ctx : contexts) {
            try {
                diningSessionService.closeSession(ctx.session.getId());
            } catch (org.springframework.orm.ObjectOptimisticLockingFailureException e) {
                throw new ApiException("Table " + ctx.tableLabel() + "'s bill was already settled");
            }
        }

        String combinedBillNumber = combinedBillNumberOf(contexts);
        stampCombinedBillNumber(creditedSaleIds, combinedBillNumber);

        java.util.Set<Long> creditedSaleIdSet = new java.util.HashSet<>(creditedSaleIds);
        List<DiningSessionDtos.TableBillSection> tableSections = contexts.stream().map(ctx -> {
            String tableBillNumber = billNumberOf(ctx.session);
            List<Long> tableSaleIds =
                    ctx.billableSales.stream().map(Sale::getId).filter(creditedSaleIdSet::contains).toList();
            stampBillNumber(tableSaleIds, tableBillNumber);

            DiningSessionDtos.TableBillSection section = new DiningSessionDtos.TableBillSection();
            section.setSessionId(ctx.session.getId());
            section.setTableId(ctx.session.getTable() == null ? null : ctx.session.getTable().getId());
            section.setTableNumber(ctx.session.getTable() == null ? null : ctx.session.getTable().getTableNumber());
            section.setBillNumber(tableBillNumber);
            section.setSaleIds(tableSaleIds);
            section.setItems(ctx.bill.getItems());
            section.setTickets(ctx.bill.getTickets());
            section.setSubtotal(ctx.bill.getSubtotal());
            section.setTaxAmount(ctx.bill.getTaxAmount());
            section.setGrandTotal(ctx.bill.getGrandTotal());
            return section;
        }).toList();

        DiningSessionDtos.CombinedBillCreditReceiptResponse receipt =
                new DiningSessionDtos.CombinedBillCreditReceiptResponse();
        receipt.setCombinedBillNumber(combinedBillNumber);
        receipt.setTables(tableSections);
        receipt.setSubtotal(contexts.stream().map(ctx -> ctx.bill.getSubtotal()).reduce(BigDecimal.ZERO, BigDecimal::add));
        receipt.setTaxAmount(contexts.stream().map(ctx -> ctx.bill.getTaxAmount()).reduce(BigDecimal.ZERO, BigDecimal::add));
        BigDecimal grandTotal =
                contexts.stream().map(ctx -> ctx.bill.getGrandTotal()).reduce(BigDecimal.ZERO, BigDecimal::add);
        receipt.setGrandTotal(grandTotal);
        receipt.setCurrency(contexts.get(0).bill.getCurrency());
        receipt.setCustomerId(customer.getId());
        receipt.setCustomerName(customer.getNameEn());
        receipt.setCreditAmount(
                contexts.stream().map(ctx -> ctx.bill.getBalanceDue()).reduce(BigDecimal.ZERO, BigDecimal::add));
        receipt.setDueAt(dueAt);
        receipt.setCreditedAt(Instant.now().toString());
        return receipt;
    }

    @Transactional
    public SaleDtos.SaleResponse credit(Long id, SaleDtos.CreditRequest request) {
        return credit(id, request, true);
    }

    /**
     * @param closeSessionIfSettled mirrors {@link #pay(Long, SaleDtos.PayRequest, boolean)}'s
     * flag of the same name — {@code true} for the public per-Sale entry
     * point above, {@code false} when called from {@link #creditDiningSessionBill}'s
     * own per-Sale loop, which already closes the session itself exactly
     * once after crediting every billable Sale on it.
     */
    private SaleDtos.SaleResponse credit(Long id, SaleDtos.CreditRequest request, boolean closeSessionIfSettled) {
        // Row lock first, then the eligibility check, then everything that can write (customer balance, credit account, stock).
        Sale sale = saleRepository.findByIdForUpdate(id).orElseThrow(() -> new ApiException("Sale not found"));
        requireSaleStoreMutable(sale);
        requireNoRefundHistoryForCredit(sale);
        Shift processingShift = resolveShiftForSaleProcessing(sale);
        if ("VOID".equals(sale.getStatus()) || "REFUNDED".equals(sale.getStatus())) {
            throw new ApiException("Cannot credit voided or refunded sale");
        }
        // Idempotent retry for /credit when caller sends clientRef / Idempotency-Key and sale is already CREDIT
        if ("CREDIT".equals(sale.getStatus()) && request != null && trimToNull(request.getClientRef()) != null) {
            if (closeSessionIfSettled) {
                closeSessionIfFullySettled(sale);
            }
            return toResponse(sale);
        }
        if ("PAID".equals(sale.getStatus())) {
            throw new ApiException("Sale is already paid");
        }
        if ("CREDIT".equals(sale.getStatus())) {
            throw new ApiException("Sale is already on credit");
        }
        Customer customer = sale.getCustomer();
        if (customer == null) {
            throw new ApiException("Customer is required for credit sale");
        }
        BigDecimal creditAmount = sale.getGrandTotal().subtract(sale.getPaidAmount());
        if (creditAmount.compareTo(BigDecimal.ZERO) <= 0) {
            throw new ApiException("No remaining balance to credit");
        }

        // Cashier-supplied due/expiration dates, if any — validated before any
        // balance mutation so an invalid request never partially applies.
        LocalDate today = BusinessTime.today();
        LocalDate dueDate = null;
        LocalDate expiresAtDate = null;
        String notes = null;
        if (request != null) {
            if (request.getDueDate() != null && !request.getDueDate().isBlank()) {
                try {
                    dueDate = LocalDate.parse(request.getDueDate().trim());
                } catch (java.time.format.DateTimeParseException ex) {
                    throw new ApiException("Invalid due date: " + request.getDueDate());
                }
                if (dueDate.isBefore(today)) {
                    throw new ApiException("Due date cannot be before the sale date");
                }
            }
            if (request.getExpiresAt() != null && !request.getExpiresAt().isBlank()) {
                try {
                    expiresAtDate = LocalDate.parse(request.getExpiresAt().trim());
                } catch (java.time.format.DateTimeParseException ex) {
                    throw new ApiException("Invalid expiration date: " + request.getExpiresAt());
                }
                LocalDate expiryFloor = dueDate != null ? dueDate : today;
                if (expiresAtDate.isBefore(expiryFloor)) {
                    throw new ApiException("Expiration date cannot be before the due date");
                }
            }
            notes = request.getNotes();
        }

        enforceCreditLimit(customer, creditAmount);
        validateSaleStockAvailable(sale, processingShift);

        BigDecimal currentBalance = customer.getCreditBalance() == null ? BigDecimal.ZERO : customer.getCreditBalance();
        BigDecimal nextBalance = currentBalance.add(creditAmount);

        customer.setCreditBalance(nextBalance);
        customerRepository.save(customer);
        CustomerCreditAccount account = creditAccountRepository.findByCustomerId(customer.getId()).orElse(null);
        if (account == null) {
            account = new CustomerCreditAccount();
            account.setCustomer(customer);
        }
        account.setBalance(nextBalance);
        account.setCreditLimit(customer.getCreditLimit());
        creditAccountRepository.save(account);

        Instant now = Instant.now();
        ZoneId zone = BusinessTime.ZONE;
        if (dueDate != null) {
            sale.setCreditDueAt(dueDate.atStartOfDay(zone).toInstant());
            sale.setCreditTermDays((int) ChronoUnit.DAYS.between(today, dueDate));
        } else {
            int termDays = parseCreditTermDays(sale.getPaymentTerms());
            sale.setCreditDueAt(now.plus(termDays, ChronoUnit.DAYS));
            sale.setCreditTermDays(termDays);
        }
        if (expiresAtDate != null) {
            sale.setCreditExpiresAt(expiresAtDate.atStartOfDay(zone).toInstant());
        }
        if (notes != null && !notes.isBlank() && (sale.getNote() == null || sale.getNote().isBlank())) {
            sale.setNote(notes);
        }
        sale.setCreditIssuedAt(now);
        sale.markCompleted(now); // completed when the credit is issued, not when it is repaid
        sale.setStatus("CREDIT");
        if (sale.getShift() == null && processingShift != null) {
            sale.setShift(processingShift);
        }
        if (!sale.isStockApplied()) {
            applyStockForSale(sale);
            sale.setStockApplied(true);
        }
        Sale saved = saleRepository.save(sale);
        var actor = userRepository.findByEmail(SecurityUtil.currentUsername()).orElse(null);
        auditService.log(actor, "SALE_CREDIT", "Sale", String.valueOf(saved.getId()), null, saved);
        if (closeSessionIfSettled) {
            closeSessionIfFullySettled(saved);
        }
        return toResponse(saved);
    }

    @Transactional
    public SaleDtos.SaleResponse confirmInvoice(Long id) {
        // Row lock (same as refund): confirmation and a refund of the same sale take turns, so confirm can never
        // read a pre-refund snapshot and re-deduct stock the refund just put back.
        Sale sale = saleRepository.findByIdForUpdate(id).orElseThrow(() -> new ApiException("Sale not found"));
        requireSaleStoreMutable(sale);
        // A refunded sale has had its stock deducted and partly/fully returned; stockApplied=false on it does NOT
        // mean "never deducted". Status alone is not trusted - any refunded line quantity also blocks.
        boolean anyLineRefunded = sale.getLines().stream()
                .anyMatch(l -> l.getRefundedQuantity() != null && l.getRefundedQuantity().compareTo(BigDecimal.ZERO) > 0);
        if ("VOID".equals(sale.getStatus()) || "REFUNDED".equals(sale.getStatus())
                || "PARTIALLY_REFUNDED".equals(sale.getStatus()) || anyLineRefunded) {
            throw new ApiException("Cannot confirm voided or refunded sale");
        }
        Sale saved = finalizeInvoiceState(sale);
        if (saved.getCustomer() != null) {
            creditCollectionService.syncBalanceForCustomer(saved.getCustomer().getId());
        }
        var actor = userRepository.findByEmail(SecurityUtil.currentUsername()).orElse(null);
        auditService.log(actor, "SALE_CONFIRM", "Sale", String.valueOf(saved.getId()), null, saved);
        return toResponse(saved);
    }

    @Transactional
    public int migrateLegacyConfirmedHolds() {
        List<Sale> legacySales = saleRepository.findLegacyConfirmedHolds();
        java.util.Set<Long> affectedCustomerIds = new java.util.HashSet<>();
        int migrated = 0;
        for (Sale sale : legacySales) {
            finalizeInvoiceState(sale);
            if (sale.getCustomer() != null && sale.getCustomer().getId() != null) {
                affectedCustomerIds.add(sale.getCustomer().getId());
            }
            migrated++;
        }
        affectedCustomerIds.forEach(creditCollectionService::syncBalanceForCustomer);
        return migrated;
    }

    private int parseCreditTermDays(String paymentTerms) {
        if (paymentTerms == null || paymentTerms.isBlank()) return 0;
        String normalized = paymentTerms.trim().toUpperCase(Locale.ROOT);
        if ("CASH".equals(normalized)) return 0;
        if ("CREDIT".equals(normalized)) return 30;
        java.util.regex.Matcher m = java.util.regex.Pattern.compile("(\\d+)").matcher(paymentTerms);
        if (m.find()) { try { return Integer.parseInt(m.group(1)); } catch (NumberFormatException ignored) {} }
        return 30;
    }

    private Sale finalizeInvoiceState(Sale sale) {
        BigDecimal remaining = sale.getGrandTotal().subtract(sale.getPaidAmount());
        validateSaleStockAvailable(sale);
        if (remaining.compareTo(BigDecimal.ZERO) <= 0) {
            sale.setStatus("PAID");
            if (sale.getPaidAt() == null) {
                sale.setPaidAt(Instant.now());
            }
            sale.markCompleted(sale.getCreditIssuedAt() != null ? sale.getCreditIssuedAt() : sale.getPaidAt());
            if (!sale.isStockApplied()) {
                applyStockForSale(sale);
            }
            if (sale.getSaleNumber() == null) {
                sale.setSaleNumber(documentNumbers == null ? DocumentNumberUtil.saleReceiptNumber(sale)
                        : documentNumbers.saleNumber(sale, () -> DocumentNumberUtil.saleReceiptNumber(sale)));
            }
            return saleRepository.save(sale);
        }

        Customer customer = sale.getCustomer();
        if (customer == null) {
            throw new ApiException("Customer is required to confirm an invoice with an outstanding balance");
        }

        int termDays = parseCreditTermDays(sale.getPaymentTerms());
        LocalDate baseDate = sale.getOrderDate() != null ? sale.getOrderDate() : BusinessTime.today();
        Instant dueAt = baseDate.plusDays(Math.max(0, termDays))
                .atTime(LocalTime.MAX)
                .atZone(BusinessTime.ZONE)
                .toInstant();

        sale.setCreditIssuedAt(sale.getCreditIssuedAt() != null ? sale.getCreditIssuedAt() : Instant.now());
        sale.markCompleted(sale.getCreditIssuedAt());
        sale.setCreditTermDays(termDays);
        sale.setCreditDueAt(dueAt);
        if (sale.getSaleNumber() == null) {
            sale.setSaleNumber(documentNumbers == null ? DocumentNumberUtil.saleNumber(sale)
                    : documentNumbers.saleNumber(sale, () -> DocumentNumberUtil.saleNumber(sale)));
        }
        sale.setStatus("CREDIT");
        if (!sale.isStockApplied()) {
            applyStockForSale(sale);
        }
        return saleRepository.save(sale);
    }

    @Transactional
    public SaleDtos.SaleResponse refund(Long id, SaleDtos.RefundRequest request) {
        // Row lock: two refunds of the same sale (double click, two terminals) take turns, and the
        // second one sees the first one's reduced totals — so the limits below are enforced
        // transactionally, not by whatever the screen last displayed.
        Sale sale = saleRepository.findByIdForUpdate(id).orElseThrow(() -> new ApiException("Sale not found"));
        requireSaleStoreMutable(sale);
        return refundLocked(sale, request, false, null);
    }

    /** The refund itself, on a sale that is already locked. {@code preApproved}: a void approval already covers it (see {@link #voidCompletedSale}). */
    private SaleDtos.SaleResponse refundLocked(Sale sale, SaleDtos.RefundRequest request, boolean preApproved, User preApprover) {
        if ("CREDIT".equals(sale.getStatus())) {
            return refundCreditSale(sale, request, preApproved, preApprover);
        }
        String refundClientRef = trimToNull(request.getClientRef());
        if (refundClientRef != null && paymentRepository.existsBySaleIdAndClientRef(sale.getId(), refundClientRef)) {
            return toResponse(sale);
        }
        if (!"PAID".equals(sale.getStatus()) && !"PARTIALLY_REFUNDED".equals(sale.getStatus())) {
            throw new ApiException("Only paid or credit sales can be refunded");
        }
        BigDecimal refundAmount = request.getAmount() != null ? request.getAmount() : calculateRefundAmount(sale, request);
        if (refundAmount.compareTo(BigDecimal.ZERO) <= 0) {
            throw new ApiException("Refund amount must be greater than zero");
        }
        if (refundAmount.compareTo(sale.getPaidAmount()) > 0) {
            throw new ApiException("Refund exceeds paid amount");
        }
        Shift refundShift = resolveShiftForSaleProcessing(sale);
        User tokenApprover = preApproved ? preApprover : refundRightOrToken(sale, request, refundAmount);
        boolean approvalRequired = !preApproved && refundNeedsApproval(sale, request, refundAmount);
        User approvingManager = tokenApprover != null ? tokenApprover
                : (approvalRequired ? verifyRefundApproval(request, sale, refundAmount) : null);
        // Does this refund take the whole sale back? (the same test as below, on the paid amount it will leave)
        boolean fullRefund = sale.getPaidAmount().subtract(refundAmount).compareTo(BigDecimal.ZERO) <= 0
                || refundAmount.compareTo(sale.getGrandTotal()) >= 0;
        // A full refund that names no items refunds everything still refundable: the stock goes back with it. A partial
        // refund returns stock only for the items it names; an amount-only partial refund is money only.
        List<SaleDtos.RefundLineRequest> stockLines = fullRefund ? linesOrRemaining(sale, request.getLines()) : request.getLines();
        validateReturnLines(sale, stockLines); // nothing is written until every line is known to be good
        requireInventoryStoreIfStockReturns(sale, stockLines); // before the payment row and the shift back-fill below
        Payment payment = new Payment();
        payment.setSale(sale);
        payment.setCustomer(sale.getCustomer());
        payment.setShift(refundShift);
        payment.setStore(paymentStore(refundShift, sale));
        payment.setMethod(normalizePaymentMethod(request.getMethod()));
        payment.setPaymentMethod(toPaymentEnum(request.getMethod()));
        payment.setStatus(Payment.PaymentStatus.REFUNDED);
        payment.setNotes(buildRefundNotes(request, approvingManager));
        payment.setAmount(refundAmount.negate());
        if (refundClientRef != null) {
            payment.setClientRef(refundClientRef.length() > 64 ? refundClientRef.substring(0, 64) : refundClientRef);
        }
        if (documentNumbers != null) {
            // the refund's own per-store number (A-R00003); a store with no prefix keeps the PAY-... reference derived from the id
            String refundNumber = documentNumbers.next(SaleStores.idOf(sale), DocumentNumberService.Type.REFUND);
            if (refundNumber != null) {
                payment.setReferenceNumber(refundNumber);
            }
        }
        Payment savedRefundPayment = paymentRepository.save(payment);
        if (savedRefundPayment != null
                && (savedRefundPayment.getReferenceNumber() == null || savedRefundPayment.getReferenceNumber().isBlank())) {
            savedRefundPayment.setReferenceNumber(DocumentNumberUtil.paymentReference(savedRefundPayment));
            paymentRepository.save(savedRefundPayment);
        }
        if (sale.getShift() == null && refundShift != null) {
            sale.setShift(refundShift);
        }
        sale.setPaidAmount(sale.getPaidAmount().subtract(refundAmount));
        sale.setStatus(fullRefund ? "REFUNDED" : "PARTIALLY_REFUNDED");
        applyReturnStock(sale, stockLines);
        // Same idempotency convention as settlePoints/applyStockForSale —
        // a no-op if this sale never attached a customer or never actually
        // settled points. Proportional for a partial refund, full for a
        // full one — see LoyaltyService#reverseForRefund.
        loyaltyService.reverseForRefund(sale, fullRefund);
        Sale saved = saleRepository.save(sale);
        var actor = userRepository.findByEmail(SecurityUtil.currentUsername()).orElse(null);
        auditService.log(actor, "SALE_REFUND", "Sale", String.valueOf(saved.getId()), null,
                buildRefundAuditPayload(saved, refundAmount, approvalRequired, approvingManager));
        if ("CASH".equalsIgnoreCase(request.getMethod())) {
            cashEventService.recordInternal(
                    refundShift,
                    "REFUND_CASH",
                    refundAmount.negate(),
                    request.getReason() != null ? request.getReason() : "Cash refund",
                    saved,
                    actor);
        }
        return toResponse(saved);
    }

    /**
     * Goods returned from a sale the customer still owes for (status CREDIT).
     *
     * <p>The returned value first cancels debt, because that is what the customer owes; only what
     * they had already paid beyond the reduced total goes back as cash:
     * <pre>
     *   newTotal   = grandTotal - returnedValue        (never below 0)
     *   cashRefund = max(0, paidAmount - newTotal)
     * </pre>
     * {@code grandTotal}/{@code totalAmount}/{@code taxAmount} are reduced by the returned value (the
     * original is kept in {@code credit_return_*}, see V149), so every balance computed as
     * "grand total - paid" — customer balance, AR, credit ledger — is right with no further change, and
     * never goes negative. Revenue and COGS reverse for the returned quantity exactly like any refund
     * (see {@link SaleFinancials}); the cash refund is a REFUNDED payment like a normal refund.
     *
     * <p>If nothing is owed any more the sale becomes REFUNDED (all of it returned) or
     * PARTIALLY_REFUNDED (settled); otherwise it stays CREDIT with the smaller debt.
     */
    private SaleDtos.SaleResponse refundCreditSale(Sale sale, SaleDtos.RefundRequest request, boolean preApproved, User preApprover) {
        String refundClientRef = trimToNull(request.getClientRef());
        if (refundClientRef != null && paymentRepository.existsBySaleIdAndClientRef(sale.getId(), refundClientRef)) {
            return toResponse(sale);
        }
        BigDecimal grand = sale.getGrandTotal();
        BigDecimal returned = request.getAmount() != null ? request.getAmount() : calculateRefundAmount(sale, request);
        if (returned.compareTo(BigDecimal.ZERO) <= 0) {
            throw new ApiException("Refund amount must be greater than zero");
        }
        if (returned.compareTo(grand) > 0) {
            throw new ApiException("Refund exceeds the sale total");
        }
        BigDecimal paid = sale.getPaidAmount() == null ? BigDecimal.ZERO : sale.getPaidAmount();
        BigDecimal newTotal = grand.subtract(returned);
        BigDecimal cashRefund = paid.subtract(newTotal).max(BigDecimal.ZERO);

        Shift refundShift = resolveShiftForSaleProcessing(sale);
        User tokenApprover = preApproved ? preApprover : refundRightOrToken(sale, request, returned);
        boolean approvalRequired = !preApproved && refundNeedsApproval(sale, request, returned);
        User approvingManager = tokenApprover != null ? tokenApprover
                : (approvalRequired ? verifyRefundApproval(request, sale, returned) : null);

        boolean returnsEverything = newTotal.signum() == 0;
        List<SaleDtos.RefundLineRequest> creditStockLines = returnsEverything
                ? linesOrRemaining(sale, request.getLines()) : request.getLines();
        validateReturnLines(sale, creditStockLines);
        requireInventoryStoreIfStockReturns(sale, creditStockLines); // before the payment row and the shift back-fill below

        BigDecimal taxPart = grand.signum() == 0
                ? BigDecimal.ZERO
                : returned.multiply(sale.getTaxAmount()).divide(grand, 2, RoundingMode.HALF_UP);

        if (cashRefund.signum() > 0) {
            Payment payment = new Payment();
            payment.setSale(sale);
            payment.setCustomer(sale.getCustomer());
            payment.setShift(refundShift);
            payment.setStore(paymentStore(refundShift, sale));
            payment.setMethod(normalizePaymentMethod(request.getMethod()));
            payment.setPaymentMethod(toPaymentEnum(request.getMethod()));
            payment.setStatus(Payment.PaymentStatus.REFUNDED);
            payment.setNotes(buildRefundNotes(request, approvingManager));
            payment.setAmount(cashRefund.negate());
            if (refundClientRef != null) {
                payment.setClientRef(refundClientRef.length() > 64 ? refundClientRef.substring(0, 64) : refundClientRef);
            }
            if (documentNumbers != null) {
                // the refund's own per-store number (A-R00003); a store with no prefix keeps the PAY-... reference derived from the id
                String refundNumber = documentNumbers.next(SaleStores.idOf(sale), DocumentNumberService.Type.REFUND);
                if (refundNumber != null) {
                    payment.setReferenceNumber(refundNumber);
                }
            }
            Payment savedRefundPayment = paymentRepository.save(payment);
        if (savedRefundPayment != null
                && (savedRefundPayment.getReferenceNumber() == null || savedRefundPayment.getReferenceNumber().isBlank())) {
            savedRefundPayment.setReferenceNumber(DocumentNumberUtil.paymentReference(savedRefundPayment));
            paymentRepository.save(savedRefundPayment);
        }
            sale.setPaidAmount(paid.subtract(cashRefund));
        }
        if (sale.getShift() == null && refundShift != null) {
            sale.setShift(refundShift);
        }

        sale.setCreditReturnAmount(sale.getCreditReturnAmount().add(returned));
        sale.setCreditReturnTax(sale.getCreditReturnTax().add(taxPart));
        sale.setCreditReturnCash(sale.getCreditReturnCash().add(cashRefund));
        sale.setGrandTotal(newTotal);
        sale.setTotalAmount(newTotal);
        sale.setTaxAmount(sale.getTaxAmount().subtract(taxPart).max(BigDecimal.ZERO));

        boolean allReturned = newTotal.signum() == 0;
        applyReturnStock(sale, allReturned ? linesOrRemaining(sale, request.getLines()) : request.getLines());

        boolean settled = sale.getPaidAmount().compareTo(newTotal) >= 0;
        if (allReturned) {
            sale.setStatus("REFUNDED");
        } else if (settled) {
            sale.setStatus("PARTIALLY_REFUNDED");
        }
        loyaltyService.reverseForRefund(sale, allReturned);

        Sale saved = saleRepository.save(sale);
        if (saved.getCustomer() != null) {
            creditCollectionService.syncBalanceForCustomer(saved.getCustomer().getId());
        }
        var actor = userRepository.findByEmail(SecurityUtil.currentUsername()).orElse(null);
        // The dated event: the Daily Report shows this return on the day it happened, not on the sale's day.
        creditReturnRepository.save(new SaleCreditReturn(saved, refundShift, returned, taxPart, cashRefund, actor));
        auditService.log(actor, "SALE_CREDIT_REFUND", "Sale", String.valueOf(saved.getId()), null,
                "Returned=" + returned + ", cashRefund=" + cashRefund + ", status=" + saved.getStatus());
        if (cashRefund.signum() > 0 && "CASH".equalsIgnoreCase(request.getMethod())) {
            cashEventService.recordInternal(
                    refundShift,
                    "REFUND_CASH",
                    cashRefund.negate(),
                    request.getReason() != null ? request.getReason() : "Cash refund",
                    saved,
                    actor);
        }
        return toResponse(saved);
    }

    /**
     * A refund needs the caller's own POS_REFUND right, or a manager's one-time approval token (action POS_REFUND, this sale).
     * A token, when sent, is consumed and its approver returned (and recorded on the refund) even if the caller holds the right.
     * A caller with neither is refused in every mode: before this release such a caller never reached the refund at all.
     */
    private User refundRightOrToken(Sale sale, SaleDtos.RefundRequest request, BigDecimal refundAmount) {
        if (policyGate == null || approvalService == null) {
            return null;
        }
        User approver = null;
        String token = request.getApprovalToken();
        if (token != null && !token.isBlank()) {
            Long approverId = approvalService.consume(token, "POS_REFUND", sale.getId(), refundAmount,
                    "POS_REFUND:sale:" + sale.getId()).orElseThrow(() ->
                            new ApiException("The manager approval is invalid, expired, already used or for another action"));
            approver = userRepository.findById(approverId).orElse(null);
        }
        if (approver == null) {
            policyGate.require(PolicyGate.Rule.REFUND_WITHOUT_APPROVAL, null, sale.getId(), refundAmount, storeIdOf(sale), sale.getId(),
                    "refund by a user without the refund right");
        }
        return approver;
    }

    private boolean requiresRefundApproval(Sale sale, SaleDtos.RefundRequest request, BigDecimal refundAmount) {
        boolean fullSaleRefund = refundAmount.compareTo(sale.getGrandTotal()) >= 0
                || refundAmount.compareTo(sale.getPaidAmount()) >= 0;
        boolean nonCashRefund = !"CASH".equalsIgnoreCase(normalizePaymentMethod(request.getMethod()));
        boolean highValueRefund = refundAmount.compareTo(REFUND_APPROVAL_THRESHOLD) >= 0;
        boolean manualAmountRefund = request.getLines() == null || request.getLines().isEmpty();
        return Boolean.TRUE.equals(request.getForceApproval())
                || fullSaleRefund
                || nonCashRefund
                || highValueRefund
                || manualAmountRefund;
    }

    /**
     * Who needs a second person for this refund. The OWNER never does. A holder of POS_REFUND refunds CASH alone up to the store's
     * refund approval limit (business_settings.refund_approval_limit, store currency); above it another holder of POS_REFUND must
     * approve. A NON-CASH refund (card, KHQR, bank transfer...) always needs that second person, at any amount. A caller without
     * the right always needs one (and only gets here with a token). Hand-built instances without the policy wiring keep the older
     * amount/method rules.
     */
    private boolean refundNeedsApproval(Sale sale, SaleDtos.RefundRequest request, BigDecimal amount) {
        if (policyGate == null || securityPolicy == null) {
            return requiresRefundApproval(sale, request, amount);
        }
        if (com.kaknnea.pos.util.RoleUtil.hasRole("OWNER")) {
            return false;
        }
        if (Boolean.TRUE.equals(request.getForceApproval()) || !policyGate.mayRefund()) {
            return true;
        }
        if (!"CASH".equalsIgnoreCase(request.getMethod())) {
            return true;
        }
        // SoD (H-02): sum cumulative cash refunds already issued on this sale so splitting a large refund
        // into multiple small partial cash refunds cannot evade the refund approval threshold.
        BigDecimal priorCashRefunded = paymentRepository.findBySaleIdOrderByCreatedAtAscIdAsc(sale.getId()).stream()
                .filter(p -> p.getAmount() != null && p.getAmount().compareTo(BigDecimal.ZERO) < 0
                        && "CASH".equalsIgnoreCase(p.getMethod()))
                .map(p -> p.getAmount().abs())
                .reduce(BigDecimal.ZERO, BigDecimal::add);
        return priorCashRefunded.add(amount).compareTo(securityPolicy.refundApprovalLimit(storeIdOf(sale))) > 0;
    }

    private User verifyRefundApproval(SaleDtos.RefundRequest request, Sale sale, BigDecimal amount) {
        if (request.getManagerEmail() == null || request.getManagerEmail().isBlank()) {
            // Answered like every other approval: 403 APPROVAL_REQUIRED naming the action, the sale and the amount, so an app
            // can open its approval dialog and retry with a token.
            throw new com.kaknnea.pos.exception.ApprovalRequiredException(
                    "This refund needs another user who may refund to approve it (a refund above your limit, or not in cash)", "POS_REFUND",
                    sale.getId(), amount == null ? null : amount.setScale(2, RoundingMode.HALF_UP));
        }
        String me = SecurityUtil.currentUsername();
        if (me != null && me.equalsIgnoreCase(request.getManagerEmail().trim())) {
            throw new ApiException("You cannot approve your own refund: another user who may refund must approve it");
        }
        if (request.getManagerPassword() == null || request.getManagerPassword().isBlank()) {
            throw new ApiException("Manager password is required for this refund");
        }
        User manager = userRepository.findByEmail(request.getManagerEmail().trim())
                .orElseThrow(() -> new ApiException("Manager not found"));
        requireActiveApprover(manager);
        if (!mayApprove(manager, PosPermissions.REFUND_APPROVE)) {
            throw new ApiException("User does not have manager privileges");
        }
        if (!managerSharesStoreOrGlobal(manager, storeIdOf(sale))) {
            throw new ApiException("Manager does not have access to this store");
        }
        if (!passwordEncoder.matches(request.getManagerPassword(), manager.getPasswordHash())) {
            recordApproverFailure(manager);
            throw new ApiException("Invalid manager credentials");
        }
        return manager;
    }

    private boolean managerSharesStoreOrGlobal(User manager, Long saleStoreId) {
        if (saleStoreId == null || userStoreRepository == null) {
            return true;
        }
        if (mayApprove(manager, java.util.List.of("SYSTEM_GLOBAL_ACCESS"))) {
            return true;
        }
        return userStoreRepository.findActiveStoreIdsByUserId(manager.getId()).contains(saleStoreId);
    }

    private void requireActiveApprover(User manager) {
        if (!manager.isActive()) {
            throw new ApiException("Approver account is inactive");
        }
        if (manager.getLockoutUntil() != null && manager.getLockoutUntil().isAfter(Instant.now())) {
            throw new ApiException("Approver account is locked. Try again later.");
        }
    }

    private void recordApproverFailure(User manager) {
        if (transactionManager != null && manager.getId() != null) {
            var tx = new org.springframework.transaction.support.TransactionTemplate(transactionManager);
            tx.setPropagationBehavior(org.springframework.transaction.TransactionDefinition.PROPAGATION_REQUIRES_NEW);
            tx.executeWithoutResult(status -> {
                User fresh = userRepository.findById(manager.getId()).orElse(manager);
                fresh.setFailedLoginAttempts(fresh.getFailedLoginAttempts() + 1);
                if (fresh.getFailedLoginAttempts() >= 5) {
                    fresh.setLockoutUntil(Instant.now().plusSeconds(15 * 60));
                    fresh.setFailedLoginAttempts(0);
                }
                userRepository.saveAndFlush(fresh);
            });
            return;
        }
        manager.setFailedLoginAttempts(manager.getFailedLoginAttempts() + 1);
        if (manager.getFailedLoginAttempts() >= 5) {
            manager.setLockoutUntil(Instant.now().plusSeconds(15 * 60));
            manager.setFailedLoginAttempts(0);
        }
        userRepository.save(manager);
    }

    private String buildRefundNotes(SaleDtos.RefundRequest request, User approvingManager) {
        StringBuilder note = new StringBuilder();
        if (request.getReason() != null && !request.getReason().isBlank()) {
            note.append(request.getReason().trim());
        }
        if (approvingManager != null) {
            if (note.length() > 0) {
                note.append(" | ");
            }
            note.append("Approved by ").append(approvingManager.getEmail());
            if (request.getApprovalReason() != null && !request.getApprovalReason().isBlank()) {
                note.append(" (").append(request.getApprovalReason().trim()).append(")");
            }
        }
        return note.length() == 0 ? null : note.toString();
    }

    private String buildRefundAuditPayload(Sale sale, BigDecimal refundAmount, boolean approvalRequired, User approvingManager) {
        StringBuilder audit = new StringBuilder();
        audit.append("Refund amount=").append(refundAmount);
        audit.append(", status=").append(sale.getStatus());
        if (approvalRequired) {
            audit.append(", approvalRequired=true");
        }
        if (approvingManager != null) {
            audit.append(", approvedBy=").append(approvingManager.getEmail());
        }
        return audit.toString();
    }

    @Transactional
    public SaleDtos.SaleResponse repayCreditSale(Long id, SaleDtos.CreditRepaymentRequest request) {
        // Pessimistic write lock — without it, two concurrent repayments can
        // both read the same paidAmount, both pass the "amount <= remaining"
        // check below, and together overpay the sale. Same lock the
        // customer-level FIFO repayment path already uses (see
        // CreditCollectionService.applyAllocations).
        Sale sale = saleRepository.findByIdForUpdate(id).orElseThrow(() -> new ApiException("Sale not found"));
        requireSaleStoreMutable(sale);
        String repayClientRef = trimToNull(request.getClientRef());
        if (repayClientRef != null && paymentRepository.existsBySaleIdAndClientRef(sale.getId(), repayClientRef)) {
            return toResponse(sale);
        }
        Shift paymentShift = resolveShiftForSaleProcessing(sale);
        if (!"CREDIT".equals(sale.getStatus())) {
            throw new ApiException("Only credit sales can be repaid");
        }
        if (request.getAmount().compareTo(BigDecimal.ZERO) <= 0) {
            throw new ApiException("Repayment amount must be greater than zero");
        }
        Customer customer = sale.getCustomer();
        if (customer == null) {
            throw new ApiException("Customer is required for credit repayment");
        }

        BigDecimal remaining = sale.getGrandTotal().subtract(sale.getPaidAmount());
        if (request.getAmount().compareTo(remaining) > 0) {
            throw new ApiException("Repayment exceeds remaining balance");
        }

        Payment payment = new Payment();
        payment.setSale(sale);
        payment.setCustomer(customer);
        payment.setShift(paymentShift);
        payment.setStore(paymentStore(paymentShift, sale));
        payment.setMethod(normalizePaymentMethod(request.getMethod()));
        payment.setPaymentMethod(toPaymentEnum(request.getMethod()));
        payment.setAmount(request.getAmount());
        payment.setNotes(request.getNotes());
        payment.setStatus(Payment.PaymentStatus.COMPLETED);
        if (repayClientRef != null) {
            payment.setClientRef(repayClientRef.length() > 64 ? repayClientRef.substring(0, 64) : repayClientRef);
        }
        Payment savedRefundPayment = paymentRepository.save(payment);
        if (savedRefundPayment != null
                && (savedRefundPayment.getReferenceNumber() == null || savedRefundPayment.getReferenceNumber().isBlank())) {
            savedRefundPayment.setReferenceNumber(DocumentNumberUtil.paymentReference(savedRefundPayment));
            paymentRepository.save(savedRefundPayment);
        }

        sale.setPaidAmount(sale.getPaidAmount().add(request.getAmount()));
        if (sale.getShift() == null && paymentShift != null) {
            sale.setShift(paymentShift);
        }
        if (sale.getPaidAmount().compareTo(sale.getGrandTotal()) >= 0) {
            sale.setStatus("PAID");
        }
        Sale saved = saleRepository.save(sale);
        if ("CASH".equals(payment.getMethod())) {
            // Cash the customer hands over to clear a credit sale is drawer cash, exactly like a cash sale.
            cashEventService.recordInternal(
                    paymentShift,
                    "CASH_REPAYMENT",
                    request.getAmount(),
                    "Credit repayment",
                    saved,
                    userRepository.findByEmail(SecurityUtil.currentUsername()).orElse(null));
        }

        // Record allocation so this repayment appears in the credit ledger
        CustomerCreditAllocation allocation = new CustomerCreditAllocation();
        allocation.setPayment(payment);
        allocation.setCustomer(customer);
        allocation.setTargetType(CustomerCreditAllocation.TargetType.SALE);
        allocation.setSale(saved);
        allocation.setAmount(request.getAmount());
        allocation.setNote(request.getNotes());
        creditAllocationRepository.save(allocation);

        // Recalculate balance from live data instead of manual subtraction
        creditCollectionService.syncBalanceForCustomer(customer.getId());

        // Only a combined-bill credit sale (see Sale#getCombinedBillNumber's
        // doc comment) earns loyalty points as it's repaid, and only while
        // BusinessSettings#loyaltyCombinedRedeemEnabled is on — a plain
        // single-table credit sale never earns points on repayment.
        if (saved.getCombinedBillNumber() != null && loyaltyService.isCombinedRedeemEnabled()) {
            loyaltyService.earnOnCreditRepayment(saved);
        }

        var actor = userRepository.findByEmail(SecurityUtil.currentUsername()).orElse(null);
        auditService.log(actor, "SALE_REPAYMENT", "Sale", String.valueOf(saved.getId()), null, saved);
        return toResponse(saved);
    }

    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private FeatureModuleService featureModuleService;

    private boolean isModuleEnabled(String moduleKey) {
        return featureModuleService == null || featureModuleService.isEnabled(moduleKey);
    }

    private void applyStockForSale(Sale sale) {
        applyStockForSale(sale, false, null);
    }

    private void applyStockForSale(Sale sale, boolean allowNegativeStock, List<String> offlineWarnings) {
        if (!isModuleEnabled(FeatureModuleService.INVENTORY)) {
            return;
        }
        // The lines are walked in sale order (the order of the receipt), but the rows they move are locked up front in
        // ascending product id - the order every other stock writer uses - so the lock order does not depend on it.
        // Locks are reentrant; a sale with nothing to deduct locks (and resolves a store) for nothing.
        List<Product> toLock = computeRequiredStockByProduct(sale).values().stream().map(RequiredStock::product).toList();
        if (!toLock.isEmpty()) {
            lockStockInProductOrder(resolveSaleInventoryStore(sale), toLock);
        }
        // Locks are held; before the first cost snapshot or stock row moves, make sure every line converts exactly, so a
        // line that cannot be stored exactly is refused before the earlier lines have been deducted.
        requireExactStockConversions(sale);
        for (SaleLine line : sale.getLines()) {
            BigDecimal remainingToDeduct = remainingStockToDeduct(line);
            if (remainingToDeduct.compareTo(BigDecimal.ZERO) <= 0) {
                continue;
            }
            // Same transaction as the stock deduction below: the cost snapshot
            // and the stock movement either both persist or both roll back.
            snapshotLineCost(line, remainingToDeduct);
            if (isAssembledBundle(line.getProduct())) {
                for (ProductBundleComponent component : line.getProduct().getBundleComponents()) {
                    if (!component.getComponentProduct().isTrackInventory()) {
                        continue;
                    }
                    applyStockMovement(sale, component.getComponentProduct(),
                            remainingToDeduct.multiply(component.getComponentQuantity()), "SALE", "Bundle sale",
                            allowNegativeStock, offlineWarnings);
                }
                line.setStockDeductedQuantity(safeLineQuantity(line.getStockDeductedQuantity()).add(remainingToDeduct));
                continue;
            }
            // Skip inventory update if product doesn't track inventory
            if (!line.getProduct().isTrackInventory()) {
                line.setStockDeductedQuantity(safeLineQuantity(line.getStockDeductedQuantity()).add(remainingToDeduct));
                continue;
            }
            applyStockMovement(sale, line.getProduct(), remainingToDeduct, "SALE", "Sale",
                    allowNegativeStock, offlineWarnings);
            line.setStockDeductedQuantity(safeLineQuantity(line.getStockDeductedQuantity()).add(remainingToDeduct));
        }
        sale.setStockApplied(isStockFullyDeducted(sale));
    }

    /**
     * Freezes the cost of what this deduction consumes onto the line (see
     * {@link SaleLine#getCostPriceAtSale}). The system's only cost mechanism is
     * the weighted-average {@code Product.cost} (per STOCK unit), so that is what
     * is captured — this is NOT FIFO or cost layers. Products that don't track
     * inventory have no weighted average; their configured {@code Product.cost}
     * (per sale unit) is used. Assembled bundles cost the sum of their components.
     *
     * <p>When a line is deducted in several steps (deferred delivery) the
     * snapshot becomes the quantity-weighted mean of the steps. If an earlier
     * step has no recorded cost the snapshot stays NULL rather than guessing.
     */
    private void snapshotLineCost(SaleLine line, BigDecimal saleQtyBeingDeducted) {
        applyLineCostSnapshot(line, saleQtyBeingDeducted);
    }

    /**
     * Package-private static entrypoint shared by {@link SaleService} and {@link DeliveryNoteService}.
     * Leaves {@code costPriceAtSale} as {@code null} whenever the product (or any assembled bundle
     * component) has no recorded {@code Product.cost}, so {@link SaleFinancials} flags uncosted revenue
     * instead of silently assuming 0 cost (100% margin).
     */
    static void applyLineCostSnapshot(SaleLine line, BigDecimal saleQtyBeingDeducted) {
        if (saleQtyBeingDeducted == null || saleQtyBeingDeducted.signum() <= 0) {
            return;
        }
        BigDecimal previouslyDeducted = safeLineQuantity(line.getStockDeductedQuantity());
        Product product = line.getProduct();
        BigDecimal totalCost;
        if (isAssembledBundle(product)) {
            totalCost = BigDecimal.ZERO;
            for (ProductBundleComponent component : product.getBundleComponents()) {
                Product componentProduct = component.getComponentProduct();
                BigDecimal componentSaleQty = saleQtyBeingDeducted.multiply(component.getComponentQuantity());
                BigDecimal compCost = componentCost(componentProduct, componentSaleQty);
                if (compCost == null) {
                    totalCost = null;
                    break;
                }
                totalCost = totalCost.add(compCost);
            }
        } else {
            totalCost = componentCost(product, saleQtyBeingDeducted);
        }
        if (totalCost == null) {
            line.setCostPriceAtSale(null);
            return;
        }
        line.setCostPriceAtSale(SaleCostMath.mergeUnitCost(
                line.getCostPriceAtSale(), previouslyDeducted, totalCost, saleQtyBeingDeducted));
    }

    /** Cost of {@code saleQty} sale-units of {@code product}, or {@code null} when the item has no cost set. */
    private static BigDecimal componentCost(Product product, BigDecimal saleQty) {
        BigDecimal unitCost = product.getCost();
        if (unitCost == null) {
            return null;
        }
        BigDecimal qty = product.isTrackInventory() ? toStockUnitQuantity(product, saleQty) : saleQty;
        return unitCost.multiply(qty);
    }

    /**
     * Exposes {@link #validateSaleStockAvailable}'s per-line/bundle-expanded
     * check, but against stock minus what every OTHER currently open Sale
     * (held ticket, submitted/accepted QR or waiter order — see {@code
     * SaleRepository.findReservedQuantitiesByProductIds}'s doc comment for
     * the exact "open" definition) already claims on the same product, not
     * just the raw store total. Called at order-placement time — {@code
     * HeldTicketService.upsert}, {@code QrOrderService.applyOrder}, {@code
     * WaiterOrderService.submitOrder} — so overselling is caught before the
     * kitchen ever prepares it, instead of only surfacing at payment/credit
     * time when the food may already be served and the bill can no longer
     * be closed at all. No persistent reservation ledger: this is a live
     * query, so cancelling/rejecting/editing an order frees its claim
     * automatically the next time this runs.
     *
     * <p>{@code sale.getId()} is passed as the exclusion — null for a
     * brand-new Sale (nothing to exclude), or the sale's own id when
     * re-validating an existing held ticket/QR order being edited, so its
     * own current claim is never counted against itself.
     */
    public void validateStockAvailableConsideringOpenOrders(Sale sale) {
        if (!isModuleEnabled(FeatureModuleService.INVENTORY)) {
            return;
        }
        // Read-only availability check (nothing is written here); the strict store rule applies where stock is locked and moved.
        // An order that carries a store (a QR / waiter order takes its table's) is checked against THAT store's stock.
        Store store = storeOfOrderForAvailabilityCheck(sale);
        if (store == null) {
            store = resolveSaleStoreForAvailabilityCheck(sale);
        }
        if (store == null) {
            return; // store unknown or ambiguous: nothing reliable to check against yet
        }
        Map<Long, RequiredStock> requiredByProduct = computeRequiredStockByProduct(sale);
        if (requiredByProduct.isEmpty()) {
            return;
        }
        List<Long> productIds = requiredByProduct.keySet().stream().sorted().toList();
        // Lock StockItem rows in ascending productId order before checking open-order reservations
        // so two concurrent QR/waiter submissions for the last unit serialize cleanly without deadlock.
        Map<Long, StockItem> lockedItems = new java.util.HashMap<>();
        for (Long productId : productIds) {
            RequiredStock required = requiredByProduct.get(productId);
            StockItem stockItem = stockItemRepository
                    .findByProductIdAndStoreIdForUpdate(productId, store.getId())
                    .orElseThrow(() -> new ApiException(insufficientStockMessage(required.product(), BigDecimal.ZERO, required.quantity())));
            lockedItems.put(productId, stockItem);
        }
        Map<Long, BigDecimal> reservedByOthers = new java.util.HashMap<>();
        saleRepository.findReservedQuantitiesByProductIds(productIds, store.getId(), sale.getId())
                .forEach(view -> reservedByOthers.put(view.getProductId(),
                        view.getReservedQty() == null ? BigDecimal.ZERO : view.getReservedQty()));
        for (Long productId : productIds) {
            RequiredStock required = requiredByProduct.get(productId);
            BigDecimal requiredStockQty = toStockUnitQuantity(required.product(), required.quantity());
            StockItem stockItem = lockedItems.get(productId);
            BigDecimal onHandStockQty = stockItem.getQuantity() == null ? BigDecimal.ZERO : stockItem.getQuantity();
            BigDecimal reservedSaleQty = reservedByOthers.getOrDefault(productId, BigDecimal.ZERO);
            BigDecimal reservedStockQty = toStockUnitQuantity(required.product(), reservedSaleQty);
            BigDecimal availableStockQty = onHandStockQty.subtract(reservedStockQty).max(BigDecimal.ZERO);
            if (availableStockQty.compareTo(requiredStockQty) < 0) {
                throw new ApiException(insufficientStockMessage(required.product(), availableStockQty, required.quantity()));
            }
        }
    }

    private void validateSaleStockAvailable(Sale sale) {
        validateSaleStockAvailable(sale, null);
    }

    /** Strict: {@code pendingShift} is the shift that will own the sale if it has none yet (a QR/waiter order being paid). */
    private void validateSaleStockAvailable(Sale sale, Shift pendingShift) {
        validateSaleStockAvailable(sale, true, pendingShift);
    }

    /**
     * @param strictStore true when stock is about to be taken (pay / credit / confirm): the sale's store must be
     *     resolvable. False when a draft is only being built or edited and its shift (and so its store) may not be
     *     known yet - nothing is written there, and the strict check runs again before any stock moves.
     */
    private void validateSaleStockAvailable(Sale sale, boolean strictStore, Shift pendingShift) {
        if (!isModuleEnabled(FeatureModuleService.INVENTORY)) {
            return;
        }
        Store store = strictStore ? resolveSaleInventoryStore(sale, pendingShift) : resolveSaleStoreForAvailabilityCheck(sale);
        if (store == null) {
            return; // draft whose store is not known yet: the strict check runs again before any stock moves
        }
        Map<Long, RequiredStock> requiredByProduct = computeRequiredStockByProduct(sale);
        // Take every lock first, in ascending product id, whatever order the lines are in; the checks below then run in
        // line order (so the first insufficient product reported is unchanged) on rows that are already locked.
        lockStockInProductOrder(store, requiredByProduct.values().stream().map(RequiredStock::product).toList());
        for (RequiredStock required : requiredByProduct.values()) {
            // The same exact quantity applyStockMovement will deduct; an inexact one is refused here, after the locks.
            BigDecimal requiredStockQty = toExactStockUnitQuantity(required.product(), required.quantity());
            lockProductBeforeStock(required.product());
            StockItem stockItem = stockItemRepository
                    .findByProductIdAndStoreIdForUpdate(required.product().getId(), store.getId())
                    .orElseThrow(() -> new ApiException(insufficientStockMessage(required.product(), BigDecimal.ZERO, required.quantity())));
            BigDecimal available = stockItem.getQuantity() == null ? BigDecimal.ZERO : stockItem.getQuantity();
            if (available.compareTo(requiredStockQty) < 0) {
                throw new ApiException(insufficientStockMessage(required.product(), available, required.quantity()));
            }
        }
    }

    /** Per-line/bundle-expanded required quantity (in each product's own sale unit) for {@code sale} — shared by {@link #validateSaleStockAvailable} and {@link #validateStockAvailableConsideringOpenOrders}. */
    private Map<Long, RequiredStock> computeRequiredStockByProduct(Sale sale) {
        Map<Long, RequiredStock> requiredByProduct = new LinkedHashMap<>();
        for (SaleLine line : sale.getLines()) {
            BigDecimal remainingToDeduct = remainingStockToDeduct(line);
            if (remainingToDeduct.compareTo(BigDecimal.ZERO) <= 0) {
                continue;
            }
            if (isAssembledBundle(line.getProduct())) {
                for (ProductBundleComponent component : line.getProduct().getBundleComponents()) {
                    Product componentProduct = component.getComponentProduct();
                    if (!componentProduct.isTrackInventory()) {
                        continue;
                    }
                    BigDecimal requiredQty = remainingToDeduct.multiply(component.getComponentQuantity());
                    addRequiredStock(requiredByProduct, componentProduct, requiredQty);
                }
                continue;
            }
            if (!line.getProduct().isTrackInventory()) {
                continue;
            }
            addRequiredStock(requiredByProduct, line.getProduct(), remainingToDeduct);
        }
        return requiredByProduct;
    }

    private void addRequiredStock(Map<Long, RequiredStock> requiredByProduct, Product product, BigDecimal quantity) {
        requiredByProduct.compute(product.getId(), (id, existing) -> {
            if (existing == null) {
                return new RequiredStock(product, quantity);
            }
            return new RequiredStock(existing.product(), existing.quantity().add(quantity));
        });
    }

    private String insufficientStockMessage(Product product, BigDecimal availableStockQty, BigDecimal requestedSaleQty) {
        BigDecimal availableSaleQty = fromStockUnitQuantity(product, availableStockQty == null ? BigDecimal.ZERO : availableStockQty);
        return "Insufficient stock for " + productDisplayName(product)
                + ". Available: " + formatQuantity(availableSaleQty)
                + ", requested: " + formatQuantity(requestedSaleQty == null ? BigDecimal.ZERO : requestedSaleQty);
    }

    private String productDisplayName(Product product) {
        return firstNonBlank(product.getNameEn(), product.getNameKm(), product.getSku(), "product #" + product.getId());
    }

    private BigDecimal fromStockUnitQuantity(Product product, BigDecimal stockQuantity) {
        BigDecimal safeStockQuantity = stockQuantity == null ? BigDecimal.ZERO : stockQuantity;
        if (!product.isTrackInventory()) {
            return safeStockQuantity;
        }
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
        BigDecimal saleFactor = normalizedUnitFactor(saleUnit);
        BigDecimal stockFactor = normalizedUnitFactor(stockUnit);
        if (saleFactor.compareTo(BigDecimal.ZERO) <= 0 || stockFactor.compareTo(BigDecimal.ZERO) <= 0) {
            return safeStockQuantity;
        }
        return safeStockQuantity.multiply(stockFactor)
                .divide(saleFactor, 3, RoundingMode.HALF_UP)
                .stripTrailingZeros();
    }

    private String formatQuantity(BigDecimal quantity) {
        return (quantity == null ? BigDecimal.ZERO : quantity)
                .stripTrailingZeros()
                .toPlainString();
    }

    private record RequiredStock(Product product, BigDecimal quantity) {
    }

    /**
     * The lines a refund returns stock for. The caller's own lines when it names some; otherwise - only for a refund that
     * takes the whole sale back - every line's remaining refundable quantity ({@code quantity - refundedQuantity}), so the
     * stock the sale deducted comes back without the client having to list it.
     */
    private List<SaleDtos.RefundLineRequest> linesOrRemaining(Sale sale, List<SaleDtos.RefundLineRequest> requested) {
        if (requested != null && !requested.isEmpty()) {
            return requested;
        }
        List<SaleDtos.RefundLineRequest> remaining = new java.util.ArrayList<>();
        for (SaleLine line : sale.getLines()) {
            BigDecimal refundable = line.getQuantity().subtract(safeLineQuantity(line.getRefundedQuantity()));
            if (refundable.signum() > 0) {
                SaleDtos.RefundLineRequest r = new SaleDtos.RefundLineRequest();
                r.setSaleLineId(line.getId());
                r.setQuantity(refundable);
                remaining.add(r);
            }
        }
        return remaining;
    }

    /**
     * Returns the stock of the refunded lines and records the refunded quantity on them.
     *
     * <p>Every line is validated BEFORE anything is changed (and by the callers before any money record is written), so a bad line can never leave an earlier one half applied.
     * The quantity put back is what the sale really deducted and has not yet given back
     * ({@code min(refunded quantity, stockDeductedQuantity)}); an assembled bundle puts back its components, exactly as the
     * sale took them. The caller holds the sale row lock ({@code findByIdForUpdate}) and the stock rows are locked while
     * they change, so two refunds of the same sale cannot both take the last unit.
     */
    /**
     * Checks refund lines against the sale without changing anything, and returns the quantity per sale line (a line named
     * twice is summed). Rejects a missing or foreign sale line, a quantity of zero or less, and more than is still
     * refundable ({@code quantity - refundedQuantity}).
     */
    private java.util.Map<Long, BigDecimal> validateReturnLines(Sale sale, List<SaleDtos.RefundLineRequest> refundLines) {
        java.util.Map<Long, BigDecimal> lineQuantities = new java.util.LinkedHashMap<>();
        if (refundLines == null || refundLines.isEmpty()) {
            return lineQuantities;
        }
        for (SaleDtos.RefundLineRequest refundLine : refundLines) {
            if (refundLine.getSaleLineId() == null) {
                throw new ApiException("Refund line is missing its sale line");
            }
            if (refundLine.getQuantity() == null || refundLine.getQuantity().compareTo(BigDecimal.ZERO) <= 0) {
                throw new ApiException("Refund quantity must be greater than zero");
            }
            lineQuantities.merge(refundLine.getSaleLineId(), refundLine.getQuantity(), BigDecimal::add);
        }
        java.util.Map<Long, SaleLine> byId = new java.util.HashMap<>();
        for (SaleLine line : sale.getLines()) {
            byId.put(line.getId(), line);
        }
        for (java.util.Map.Entry<Long, BigDecimal> e : lineQuantities.entrySet()) {
            SaleLine line = byId.get(e.getKey());
            if (line == null) {
                throw new ApiException("Refund line not found on sale");
            }
            BigDecimal refundableQty = line.getQuantity().subtract(safeLineQuantity(line.getRefundedQuantity()));
            if (e.getValue().compareTo(refundableQty) > 0) {
                throw new ApiException("Refund quantity exceeds remaining sold quantity");
            }
        }
        return lineQuantities;
    }

    /**
     * A refund that puts tracked stock back must know which store it goes to, and that is decided by the sale's own
     * shift (see {@link InventoryStoreResolver}) - never by whoever processes the refund. Resolved here, before any
     * write and before a shiftless sale is back-filled with the operator's shift, so an ambiguous multi-store
     * installation refuses the refund instead of restocking the operator's store. A refund that returns no tracked
     * stock (money only, or lines with nothing deducted) needs no store and is left alone.
     */
    private void requireInventoryStoreIfStockReturns(Sale sale, List<SaleDtos.RefundLineRequest> refundLines) {
        if (refundLines == null || refundLines.isEmpty()) {
            return;
        }
        java.util.Map<Long, BigDecimal> lineQuantities = validateReturnLines(sale, refundLines);
        List<Product> restored = new java.util.ArrayList<>();
        for (SaleLine line : sale.getLines()) {
            BigDecimal returnQty = lineQuantities.getOrDefault(line.getId(), BigDecimal.ZERO);
            if (returnQty.signum() > 0 && returnQty.min(safeLineQuantity(line.getStockDeductedQuantity())).signum() > 0) {
                collectTrackedStockProducts(line, restored);
            }
        }
        if (!restored.isEmpty()) {
            resolveSaleInventoryStore(sale);
        }
    }

    private void applyReturnStock(Sale sale, List<SaleDtos.RefundLineRequest> refundLines) {
        if (!isModuleEnabled(FeatureModuleService.INVENTORY)) {
            return;
        }
        if (refundLines == null || refundLines.isEmpty()) {
            return;
        }
        // validated again here so this method is safe on its own; the callers validate first so that no money record is
        // written for a refund whose lines are bad
        java.util.Map<Long, BigDecimal> lineQuantities = validateReturnLines(sale, refundLines);
        // lock what is about to be restored in ascending product id, not in line order
        List<Product> toLock = new java.util.ArrayList<>();
        for (SaleLine line : sale.getLines()) {
            BigDecimal returnQty = lineQuantities.getOrDefault(line.getId(), BigDecimal.ZERO);
            if (returnQty.signum() > 0 && returnQty.min(safeLineQuantity(line.getStockDeductedQuantity())).signum() > 0) {
                collectTrackedStockProducts(line, toLock);
            }
        }
        if (!toLock.isEmpty()) {
            lockStockInProductOrder(resolveSaleInventoryStore(sale), toLock);
        }
        // apply
        for (SaleLine line : sale.getLines()) {
            BigDecimal returnQty = lineQuantities.getOrDefault(line.getId(), BigDecimal.ZERO);
            if (returnQty.compareTo(BigDecimal.ZERO) <= 0) {
                continue;
            }
            BigDecimal alreadyRefunded = safeLineQuantity(line.getRefundedQuantity());
            BigDecimal restoreQty = returnQty.min(safeLineQuantity(line.getStockDeductedQuantity()));
            if (restoreQty.signum() > 0) {
                if (isAssembledBundle(line.getProduct())) {
                    for (ProductBundleComponent component : line.getProduct().getBundleComponents()) {
                        if (!component.getComponentProduct().isTrackInventory()) {
                            continue;
                        }
                        reverseStockMovement(line.getProduct(), component.getComponentProduct(),
                                restoreQty.multiply(component.getComponentQuantity()), "RETURN", "Bundle refund", sale);
                    }
                } else if (line.getProduct().isTrackInventory()) {
                    reverseStockMovement(line.getProduct(), line.getProduct(), restoreQty, "RETURN", "Refund", sale);
                }
            }
            line.setRefundedQuantity(alreadyRefunded.add(returnQty));
            reduceStockDeductedQuantity(line, restoreQty);
        }
        sale.setStockApplied(isStockFullyDeducted(sale));
    }

    /**
     * Puts back, as RETURN movements, whatever stock this sale still has deducted — what
     * {@link #applyStockForSale} took, less anything already returned by a refund — and clears the
     * markers so the same stock can't be returned twice. A no-op for a ticket that never deducted any.
     */
    private void restoreDeductedStock(Sale sale) {
        if (!isModuleEnabled(FeatureModuleService.INVENTORY)) {
            return;
        }
        if (!sale.isStockApplied()
                && sale.getLines().stream().noneMatch(l -> safeLineQuantity(l.getStockDeductedQuantity()).signum() > 0)) {
            return;
        }
        List<Product> toLock = new java.util.ArrayList<>();
        for (SaleLine line : sale.getLines()) {
            if (safeLineQuantity(line.getStockDeductedQuantity()).signum() > 0) {
                collectTrackedStockProducts(line, toLock);
            }
        }
        if (!toLock.isEmpty()) {
            lockStockInProductOrder(resolveSaleInventoryStore(sale), toLock);
        }
        for (SaleLine line : sale.getLines()) {
            BigDecimal deducted = safeLineQuantity(line.getStockDeductedQuantity());
            if (deducted.signum() <= 0) {
                continue;
            }
            if (isAssembledBundle(line.getProduct())) {
                for (ProductBundleComponent component : line.getProduct().getBundleComponents()) {
                    if (component.getComponentProduct().isTrackInventory()) {
                        reverseStockMovement(line.getProduct(), component.getComponentProduct(),
                                deducted.multiply(component.getComponentQuantity()), "RETURN", "Void", sale);
                    }
                }
            } else if (line.getProduct().isTrackInventory()) {
                reverseStockMovement(line.getProduct(), line.getProduct(), deducted, "RETURN", "Void", sale);
            }
            line.setStockDeductedQuantity(BigDecimal.ZERO);
        }
        sale.setStockApplied(false);
    }

    private static boolean isAssembledBundle(Product product) {
        return "BUNDLE".equals(product.getProductType()) && "ASSEMBLED_ON_SALE".equals(product.getBundleMode());
    }

    /**
     * Lock order for everything that moves stock is Product -> StockItem -> StockMovement (the same as
     * InventoryService.stockIn/adjust/postCount). The movement insert takes a shared lock on the parent product row
     * through its foreign key, so a path that locked the stock row first and the product second could deadlock with a
     * stock-in or adjustment of the same product. Reentrant within one transaction.
     */
    private void lockProductBeforeStock(Product product) {
        productRepository.findByIdForUpdate(product.getId())
                .orElseThrow(() -> new ApiException("Product not found"));
    }

    /**
     * Locks, for each distinct product, its row and then its stock row in {@code store}, in ASCENDING product id - the
     * order the transfer, production, conversion and inventory writers use - however the caller's list is ordered.
     * Doing this before any quantity moves means a multi-product sale takes its locks in the same order as every other
     * writer of those products, so two of them cannot each hold what the other wants next. A missing stock row is not
     * an error here; the caller decides what that means.
     */
    private void lockStockInProductOrder(Store store, java.util.Collection<Product> products) {
        java.util.Map<Long, Product> byId = new java.util.TreeMap<>();
        for (Product product : products) {
            byId.putIfAbsent(product.getId(), product);
        }
        for (Product product : byId.values()) {
            lockProductBeforeStock(product);
            stockItemRepository.findByProductIdAndStoreIdForUpdate(product.getId(), store.getId());
        }
    }

    /** The inventory-tracked products whose stock {@code line} moves: its components if it is an assembled bundle, else itself. */
    private void collectTrackedStockProducts(SaleLine line, List<Product> into) {
        if (isAssembledBundle(line.getProduct())) {
            for (ProductBundleComponent component : line.getProduct().getBundleComponents()) {
                if (component.getComponentProduct().isTrackInventory()) {
                    into.add(component.getComponentProduct());
                }
            }
        } else if (line.getProduct().isTrackInventory()) {
            into.add(line.getProduct());
        }
    }

    private void applyStockMovement(Sale sale, Product product, BigDecimal quantity, String type, String reason) {
        applyStockMovement(sale, product, quantity, type, reason, false, null);
    }

    private void applyStockMovement(Sale sale, Product product, BigDecimal quantity, String type, String reason,
            boolean allowNegativeStock, List<String> offlineWarnings) {
        Store store = resolveSaleInventoryStore(sale);
        lockProductBeforeStock(product);
        StockItem item = stockItemRepository.findByProductIdAndStoreIdForUpdate(product.getId(), store.getId())
                .orElseGet(() -> {
                    if (!allowNegativeStock) {
                        throw new ApiException(insufficientStockMessage(product, BigDecimal.ZERO, quantity));
                    }
                    StockItem created = new StockItem();
                    created.setProduct(product);
                    created.setStore(store);
                    created.setQuantity(BigDecimal.ZERO);
                    created.setLowStockThreshold(product.getLowStockThreshold());
                    return stockItemRepository.save(created);
                });
        // One exact stock-unit quantity, used for the sufficiency check, the stock row and the movement record below.
        BigDecimal stockQuantity = toExactStockUnitQuantity(product, quantity);
        BigDecimal newQty = item.getQuantity().subtract(stockQuantity);
        if (newQty.compareTo(BigDecimal.ZERO) < 0) {
            if (!allowNegativeStock) {
                throw new ApiException(insufficientStockMessage(product, item.getQuantity(), quantity));
            }
            if (offlineWarnings != null) {
                String sku = product.getSku() != null ? product.getSku() : String.valueOf(product.getId());
                offlineWarnings.add("OFFLINE_STOCK_NEGATIVE:" + sku + "=" + newQty.stripTrailingZeros().toPlainString());
            }
        }
        item.setQuantity(newQty);
        stockItemRepository.save(item);
        if (stockBatchService != null) {
            if (allowNegativeStock) {
                stockBatchService.deductFefoAllowNegative(store, product, stockQuantity, BusinessTime.today(), offlineWarnings);
            } else {
                stockBatchService.deductFefo(store, product, stockQuantity, BusinessTime.today());
            }
        }
        StockMovement movement = new StockMovement();
        movement.setProduct(product);
        movement.setStore(store);
        movement.setMovementType(type);
        movement.setQuantity(stockQuantity.negate());
        movement.setReason(movementReason(reason, sale, null));
        movement.setCreatedBy(SecurityUtil.currentUsername());
        stockMovementRepository.save(movement);
    }

    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private StockBatchService stockBatchService;

    private void reverseStockMovement(Product sourceProduct, Product product, BigDecimal quantity, String type, String reason, Sale sale) {
        Store store = resolveSaleInventoryStore(sale);
        lockProductBeforeStock(product);
        StockItem item = stockItemRepository.findByProductIdAndStoreIdForUpdate(product.getId(), store.getId())
                .orElseGet(() -> {
                    StockItem s = new StockItem();
                    s.setProduct(product);
                    s.setStore(store);
                    s.setQuantity(BigDecimal.ZERO);
                    s.setLowStockThreshold(product.getLowStockThreshold());
                    return stockItemRepository.save(s);
                });
        BigDecimal stockQuantity = toExactStockUnitQuantity(product, quantity);
        item.setQuantity(item.getQuantity().add(stockQuantity));
        stockItemRepository.save(item);
        if (stockBatchService != null) {
            stockBatchService.restoreIfTracked(store, product, stockQuantity, movementReason(reason, sale, null));
        }
        StockMovement movement = new StockMovement();
        movement.setProduct(product);
        movement.setStore(store);
        movement.setMovementType(type);
        movement.setQuantity(stockQuantity);
        String sourceProductName = sourceProduct != null && !sourceProduct.getId().equals(product.getId())
                ? sourceProduct.getNameEn()
                : null;
        movement.setReason(movementReason(reason, sale, sourceProductName));
        movement.setCreatedBy(SecurityUtil.currentUsername());
        stockMovementRepository.save(movement);
    }

    private String movementReason(String reason, Sale sale, String sourceProductName) {
        StringBuilder text = new StringBuilder(reason);
        if (sourceProductName != null && !sourceProductName.isBlank()) {
            text.append(" - ").append(sourceProductName);
        }
        String reference = sale.getSaleNumber() != null && !sale.getSaleNumber().isBlank()
                ? sale.getSaleNumber()
                : sale.getId() != null ? "sale#" + sale.getId() : null;
        if (reference != null) {
            text.append(" [").append(reference).append(']');
        }
        return text.toString();
    }

    private BigDecimal remainingStockToDeduct(SaleLine line) {
        return line.getQuantity().subtract(safeLineQuantity(line.getStockDeductedQuantity()));
    }

    private void reduceStockDeductedQuantity(SaleLine line, BigDecimal quantity) {
        BigDecimal nextValue = safeLineQuantity(line.getStockDeductedQuantity()).subtract(quantity);
        if (nextValue.compareTo(BigDecimal.ZERO) < 0) {
            nextValue = BigDecimal.ZERO;
        }
        line.setStockDeductedQuantity(nextValue);
    }

    private boolean isStockFullyDeducted(Sale sale) {
        return sale.getLines().stream().allMatch(line -> {
            if (isAssembledBundle(line.getProduct()) || line.getProduct().isTrackInventory()) {
                return remainingStockToDeduct(line).compareTo(BigDecimal.ZERO) <= 0;
            }
            return true;
        });
    }

    private static BigDecimal safeLineQuantity(BigDecimal value) {
        return value == null ? BigDecimal.ZERO : value;
    }

    /**
     * LEGACY, lossy: rounds to 3 decimals (HALF_UP). No longer used by the sale deduction or its stock check - those use
     * {@link #toExactStockUnitQuantity}. Still used, unchanged, by the cost snapshot ({@link #componentCost}, whose
     * figures this phase must not move), by the held-ticket availability check, and (via {@link #reverseStockMovement})
     * by refund and void restores, which are separate paths. Note for the follow-up that converts them: a restore that
     * still rounds here will not put back exactly what an exact deduction took when the stock quantity has more than
     * 3 decimals.
     */
    private static BigDecimal toStockUnitQuantity(Product product, BigDecimal saleQuantity) {
        BigDecimal safeSaleQuantity = saleQuantity == null ? BigDecimal.ZERO : saleQuantity;
        QuantityMath.Factor factor = saleToStockFactor(product);
        if (factor == null) {
            return safeSaleQuantity;
        }
        return safeSaleQuantity.multiply(factor.numerator())
                .divide(factor.denominator(), 3, RoundingMode.HALF_UP)
                .stripTrailingZeros();
    }

    /**
     * Sale unit to stock unit: {@code quantity x saleFactor / stockFactor}, expressed as one conversion step; or null when
     * no conversion applies (an untracked product, a missing or identical unit, units of different base groups, or a
     * non-positive factor), in which case the sale quantity IS the stock quantity. This is exactly the set of cases in
     * which the legacy conversion returned its input untouched.
     */
    private static QuantityMath.Factor saleToStockFactor(Product product) {
        return ProductUnitRules.saleToStockFactor(product);
    }

    private BigDecimal toExactStockUnitQuantity(Product product, BigDecimal saleQuantity) {
        return ProductUnitRules.toExactStockUnitQuantity(product, saleQuantity, productDisplayName(product) + " stock quantity");
    }

    /**
     * Input-only check of every sale line's quantity (positive, at most 3 decimals, within the DECIMAL(22,3) bound),
     * run before anything is loaded, built or written. The quantity itself is never altered. No separate sale-line
     * maximum is applied: none has been confirmed. Money is not validated or rounded here.
     */
    private void requireValidSaleLineQuantities(SaleDtos.SaleCreateRequest request) {
        if (request.getLines() == null) {
            return;
        }
        int number = 0;
        for (SaleDtos.SaleLineRequest lineReq : request.getLines()) {
            number++;
            QuantityMath.requireEntryQuantity(lineReq.getQuantity(), "Line " + number + " quantity", true, null);
        }
    }

    /**
     * Refuses, before any cost snapshot or stock row changes, a line whose stock-unit quantity is not exact. Walks the
     * lines exactly as {@link #applyStockForSale} does (assembled bundles by component, then tracked products).
     */
    private void requireExactStockConversions(Sale sale) {
        for (SaleLine line : sale.getLines()) {
            BigDecimal remainingToDeduct = remainingStockToDeduct(line);
            if (remainingToDeduct.compareTo(BigDecimal.ZERO) <= 0) {
                continue;
            }
            if (isAssembledBundle(line.getProduct())) {
                for (ProductBundleComponent component : line.getProduct().getBundleComponents()) {
                    if (component.getComponentProduct().isTrackInventory()) {
                        toExactStockUnitQuantity(component.getComponentProduct(),
                                remainingToDeduct.multiply(component.getComponentQuantity()));
                    }
                }
                continue;
            }
            if (line.getProduct().isTrackInventory()) {
                toExactStockUnitQuantity(line.getProduct(), remainingToDeduct);
            }
        }
    }

    private BigDecimal normalizedUnitFactor(Unit unit) {
        if (unit == null || unit.getConversionFactor() == null || unit.getConversionFactor().compareTo(BigDecimal.ZERO) <= 0) {
            return BigDecimal.ONE;
        }
        return unit.getConversionFactor();
    }

    private boolean isEstimateStatus(String status) {
        return status != null && status.toUpperCase(Locale.ROOT).startsWith("ESTIMATE");
    }

    // ── Estimate/Quotation methods ───────────────────────────────────────────

    @Transactional
    public SaleDtos.SaleResponse createEstimate(SaleDtos.SaleCreateRequest request) {
        requireValidSaleLineQuantities(request);
        Sale sale = new Sale();
        sale.setStatus("ESTIMATE");
        sale.setClientRef(request.getClientRef());
        sale.setDisplayName(trimToNull(request.getDisplayName()));
        sale.setCreatedBy(userRepository.findByEmail(SecurityUtil.currentUsername()).orElseThrow());

        if (request.getCustomerId() != null) {
            sale.setCustomer(customerRepository.findById(request.getCustomerId()).orElse(null));
        }

        sale.setOrderDate(parseDateOrDefault(request.getOrderDate(), BusinessTime.today()));
        sale.setDeliveryDate(parseDate(request.getDeliveryDate()));
        sale.setPaymentTerms(resolvePaymentTerms(request.getPaymentTerms(), sale.getCustomer()));
        sale.setDeliveryCharge(safeAmount(request.getDeliveryCharge()));
        sale.setOtherCharge(safeAmount(request.getOtherCharge()));
        sale.setDepositAmount(safeAmount(request.getDepositAmount()));

        // Parse estimate expiry (default 30 days)
        LocalDate expiry = parseDate(request.getEstimateExpiryDate());
        if (expiry == null) {
            expiry = BusinessTime.today().plusDays(30);
        }
        sale.setEstimateExpiryDate(expiry);

        // Read once per sale: every line is stamped with, and the sale freezes,
        // the Global Tax switch as it is right now.
        final TaxCalculator.TaxContext taxContext = TaxCalculator.TaxContext.resolve(businessSettingsRepository);
        List<SaleLine> lines = request.getLines().stream().map(lineReq -> {
            Product product = productRepository.findById(lineReq.getProductId())
                .orElseThrow(() -> new ApiException("Product not found"));
            QuantityMath.requireUnitQuantity(lineReq.getQuantity(), "Line quantity", ProductUnitRules.saleAllowsFraction(product));
            BigDecimal unitPrice = resolveUnitPriceWithModifiers(lineReq, product, sale.getCustomer());
            SaleLine line = new SaleLine();
            line.setSale(sale);
            line.setProduct(product);
            line.setQuantity(lineReq.getQuantity());
            line.setUnitPrice(unitPrice);
            line.setLineDiscount(lineReq.getLineDiscount() == null ? BigDecimal.ZERO : lineReq.getLineDiscount());
            TaxCalculator.stampFromProduct(line, product, taxContext);
            line.setLineNote(lineReq.getNote());
            line.setModifierSummary(lineReq.getModifierSummary());
            line.setModifierData(lineReq.getModifierData());
            BigDecimal lineTotal = unitPrice.multiply(lineReq.getQuantity())
                .subtract(line.getLineDiscount());
            line.setLineTotal(lineTotal);
            return line;
        }).collect(Collectors.toList());
        sale.getLines().clear();
        sale.getLines().addAll(lines);

        enforcePricingPolicy(request, sale); // an estimate is a priced offer: same price and discount rules as a sale
        BigDecimal subtotal = lines.stream().map(SaleLine::getLineTotal).reduce(BigDecimal.ZERO, BigDecimal::add);
        BigDecimal discount = request.getInvoiceDiscount() == null ? BigDecimal.ZERO : request.getInvoiceDiscount();
        BigDecimal taxable = subtotal.subtract(discount);
        BigDecimal taxAmount = TaxCalculator.applyLineTaxes(lines, discount, taxContext.inclusive());
        BigDecimal grandTotal = (taxContext.inclusive() ? taxable : taxable.add(taxAmount))
                .add(sale.getDeliveryCharge()).add(sale.getOtherCharge());
        sale.setSubtotal(subtotal);
        sale.setDiscountAmount(discount);
        sale.setTaxRate(TaxCalculator.blendedTaxRate(taxable, taxAmount));
        sale.setTaxAmount(taxAmount);
        sale.setGlobalTaxEnabled(taxContext.mode() != TaxCalculator.TaxMode.NONE);
        sale.setTaxMode(taxContext.mode().name());
        sale.setGrandTotal(grandTotal);
        sale.setTotalAmount(grandTotal);
        sale.setPaidAmount(BigDecimal.ZERO);
        sale.setChangeAmount(BigDecimal.ZERO);
        sale.setNote(request.getNote());
        sale.setOrderMode(request.getOrderMode());
        sale.setDeliveryRecipientName(request.getDeliveryRecipientName());
        sale.setDeliveryPhone(request.getDeliveryPhone());
        sale.setDeliveryAddress(request.getDeliveryAddress());
        sale.setDeliveryLandmark(request.getDeliveryLandmark());
        sale.setDeliveryNote(request.getDeliveryNote());

        // Estimates do NOT deduct stock
        Sale saved = saleRepository.save(sale);
        var actor = userRepository.findByEmail(SecurityUtil.currentUsername()).orElse(null);
        auditService.log(actor, "ESTIMATE_CREATE", "Sale", String.valueOf(saved.getId()), null, saved);
        return toResponse(saved);
    }

    @Transactional
    public SaleDtos.SaleResponse sendEstimate(Long id) {
        Sale sale = saleRepository.findById(id)
                .orElseThrow(() -> new ApiException("Estimate not found"));
        if (!isEstimateStatus(sale.getStatus())) {
            throw new ApiException("Only estimates can be sent");
        }
        if ("ESTIMATE_SENT".equals(sale.getStatus())) {
            return toResponse(sale); // already sent — idempotent
        }
        if (!"ESTIMATE".equals(sale.getStatus()) && !"ESTIMATE_SENT".equals(sale.getStatus())) {
            throw new ApiException("Only draft estimates can be sent");
        }

        sale.setStatus("ESTIMATE_SENT");
        sale.setEstimateSentAt(Instant.now());
        Sale saved = saleRepository.save(sale);
        var actor = userRepository.findByEmail(SecurityUtil.currentUsername()).orElse(null);
        auditService.log(actor, "ESTIMATE_SENT", "Sale", String.valueOf(id), null, saved);

        // Generate PDF and email if customer has email
        if (saved.getCustomer() != null && saved.getCustomer().getEmail() != null
                && !saved.getCustomer().getEmail().isBlank()) {
            try {
                byte[] pdf = generateEstimatePdf(saved);
                emailService.sendEstimate(
                    saved.getCustomer().getEmail(),
                    saved.getCustomer().getDisplayName(),
                    toResponse(saved),
                    pdf);
            } catch (Exception e) {
                // Log but don't fail — estimate was still sent
                log.warn("Failed to email estimate {}: {}", saved.getId(), e.getMessage());
            }
        }

        return toResponse(saved);
    }

    @Transactional
    public SaleDtos.SaleResponse acceptEstimate(Long id) {
        Sale sale = saleRepository.findById(id)
                .orElseThrow(() -> new ApiException("Estimate not found"));
        if (!"ESTIMATE_SENT".equals(sale.getStatus())) {
            throw new ApiException("Only sent estimates can be accepted");
        }
        sale.setStatus("ESTIMATE_ACCEPTED");
        sale.setEstimateAcceptedAt(Instant.now());
        Sale saved = saleRepository.save(sale);
        var actor = userRepository.findByEmail(SecurityUtil.currentUsername()).orElse(null);
        auditService.log(actor, "ESTIMATE_ACCEPTED", "Sale", String.valueOf(id), null, saved);
        return toResponse(saved);
    }

    @Transactional
    public SaleDtos.SaleResponse declineEstimate(Long id, String reason) {
        Sale sale = saleRepository.findById(id)
                .orElseThrow(() -> new ApiException("Estimate not found"));
        if (!isEstimateStatus(sale.getStatus()) || "ESTIMATE_ACCEPTED".equals(sale.getStatus())
                || "ESTIMATE_DECLINED".equals(sale.getStatus())) {
            throw new ApiException("Estimate cannot be declined in its current state");
        }
        sale.setStatus("ESTIMATE_DECLINED");
        sale.setEstimateDeclinedAt(Instant.now());
        sale.setEstimateDeclineReason(reason);
        Sale saved = saleRepository.save(sale);
        var actor = userRepository.findByEmail(SecurityUtil.currentUsername()).orElse(null);
        auditService.log(actor, "ESTIMATE_DECLINED", "Sale", String.valueOf(id), reason, saved);
        return toResponse(saved);
    }

    @Transactional
    public SaleDtos.SaleResponse convertEstimateToSale(Long id) {
        Sale estimate = saleRepository.findById(id)
                .orElseThrow(() -> new ApiException("Estimate not found"));
        if (!"ESTIMATE_ACCEPTED".equals(estimate.getStatus())) {
            throw new ApiException("Only accepted estimates can be converted to a sale");
        }

        // Create new Sale from estimate data
        Sale sale = new Sale();
        sale.setStatus("DRAFT");
        sale.setDisplayName(estimate.getDisplayName());
        sale.setCustomer(estimate.getCustomer());
        sale.setCreatedBy(estimate.getCreatedBy());
        sale.setOrderDate(BusinessTime.today());
        sale.setDeliveryDate(estimate.getDeliveryDate());
        sale.setPaymentTerms(estimate.getPaymentTerms());
        sale.setDeliveryCharge(estimate.getDeliveryCharge());
        sale.setOtherCharge(estimate.getOtherCharge());
        sale.setDepositAmount(estimate.getDepositAmount());
        sale.setNote(estimate.getNote());
        sale.setOrderMode(estimate.getOrderMode());
        sale.setDeliveryRecipientName(estimate.getDeliveryRecipientName());
        sale.setDeliveryPhone(estimate.getDeliveryPhone());
        sale.setDeliveryAddress(estimate.getDeliveryAddress());
        sale.setDeliveryLandmark(estimate.getDeliveryLandmark());
        sale.setDeliveryNote(estimate.getDeliveryNote());
        sale.setConvertedFromEstimateId(estimate.getId());

        // Copy line items
        List<SaleLine> lines = estimate.getLines().stream().map(el -> {
            SaleLine line = new SaleLine();
            line.setSale(sale);
            line.setProduct(el.getProduct());
            line.setQuantity(el.getQuantity());
            line.setUnitPrice(el.getUnitPrice());
            line.setLineDiscount(el.getLineDiscount());
            line.setLineTotal(el.getLineTotal());
            // The estimate's frozen tax carries over as quoted — converting it
            // must not re-price the customer against today's settings (and the
            // sale's tax below is copied from the estimate, so the lines have
            // to agree with it).
            line.setTaxEnabled(el.isTaxEnabled());
            line.setTaxRate(el.getTaxRate());
            line.setTaxableAmount(el.getTaxableAmount());
            line.setTaxAmount(el.getTaxAmount());
            line.setLineNote(el.getLineNote());
            line.setModifierSummary(el.getModifierSummary());
            line.setModifierData(el.getModifierData());
            return line;
        }).collect(Collectors.toList());
        sale.getLines().clear();
        sale.getLines().addAll(lines);

        sale.setSubtotal(estimate.getSubtotal());
        sale.setDiscountAmount(estimate.getDiscountAmount());
        sale.setTaxRate(estimate.getTaxRate());
        sale.setTaxAmount(estimate.getTaxAmount());
        sale.setGlobalTaxEnabled(estimate.isGlobalTaxEnabled());
        sale.setTaxMode(estimate.getTaxMode());
        sale.setGrandTotal(estimate.getGrandTotal());
        sale.setTotalAmount(estimate.getGrandTotal());
        sale.setPaidAmount(BigDecimal.ZERO);
        sale.setChangeAmount(BigDecimal.ZERO);
        sale.setClientRef(null); // don't reuse clientRef
        sale.setExchangeRateKhr(currentKhrExchangeRate());

        Sale saved = saleRepository.save(sale);

        // Mark estimate as converted
        estimate.setStatus("ESTIMATE_CONVERTED");
        saleRepository.save(estimate);

        var actor = userRepository.findByEmail(SecurityUtil.currentUsername()).orElse(null);
        auditService.log(actor, "ESTIMATE_CONVERTED", "Sale", String.valueOf(estimate.getId()),
                "Converted to sale #" + saved.getId(), saved);
        auditService.log(actor, "SALE_CREATE_FROM_ESTIMATE", "Sale", String.valueOf(saved.getId()),
                "Created from estimate #" + estimate.getId(), saved);
        return toResponse(saved);
    }

    @Transactional(readOnly = true)
    public List<SaleDtos.SaleResponse> listEstimates(String status) {
        List<Sale> sales;
        if (status != null && !status.isBlank()) {
            sales = saleRepository.findEstimatesByStatus(status);
        } else {
            sales = saleRepository.findEstimates();
        }
        if (storeScope != null) {
            StoreScopeGuard.ListScope scope = storeScope.listScope(null, "estimate");
            sales = storeScope.filterRows(scope, sales, SaleService::storeIdOf);
        }
        return sales.stream().map(this::toResponse).collect(Collectors.toList());
    }

    @Transactional(readOnly = true)
    public byte[] estimatePdf(Long id) {
        Sale sale = saleRepository.findById(id)
                .orElseThrow(() -> new ApiException("Estimate not found"));
        requireSaleStoreVisible(sale);
        if (!isEstimateStatus(sale.getStatus())) {
            throw new ApiException("Not an estimate");
        }
        return generateEstimatePdf(sale);
    }

    private byte[] generateEstimatePdf(Sale sale) {
        String html = buildEstimateHtml(sale);
        return pdfService.renderHtmlToPdf(html);
    }

    private String buildEstimateHtml(Sale sale) {
        BusinessSettings settings = businessSettingsRepository.findFirstByOrderByIdAsc().orElse(null);
        String bizName = (settings != null && settings.getBusinessName() != null && !settings.getBusinessName().isBlank())
                ? settings.getBusinessName() : "KAKNNEA POS";
        String createdDate = sale.getCreatedAt() != null
                ? java.time.ZonedDateTime.ofInstant(sale.getCreatedAt(), BusinessTime.ZONE)
                        .format(java.time.format.DateTimeFormatter.ISO_LOCAL_DATE)
                : "";
        StringBuilder sb = new StringBuilder();
        sb.append("<!DOCTYPE html><html><head><meta charset='utf-8'>")
          .append("<style>")
          .append("body{font-family: 'Noto Sans Khmer', 'Khmer OS', sans-serif; margin:40px; color:#333;}")
          .append(".header{display:flex; justify-content:space-between; margin-bottom:40px;}")
          .append(".estimate-badge{font-size:24px; font-weight:bold; color:#6366f1; border:2px solid #6366f1; display:inline-block; padding:4px 16px; border-radius:6px;}")
          .append(".status-badge{padding:4px 12px; border-radius:4px; font-size:12px; font-weight:bold; text-transform:uppercase;}")
          .append(".status-ESTIMATE{background:#e0e7ff; color:#4338ca;}")
          .append(".status-ESTIMATE_SENT{background:#fef3c7; color:#b45309;}")
          .append(".status-ESTIMATE_ACCEPTED{background:#d1fae5; color:#047857;}")
          .append("table{width:100%; border-collapse:collapse; margin-top:20px;}")
          .append("th{background:#f8fafc; text-align:left; padding:8px 12px; border-bottom:2px solid #e2e8f0; font-size:13px; text-transform:uppercase; color:#64748b;}")
          .append("td{padding:8px 12px; border-bottom:1px solid #e2e8f0; font-size:14px;}")
          .append(".totals{text-align:right; margin-top:20px;}")
          .append(".totals table{width:300px; margin-left:auto;}")
          .append(".totals td{padding:6px 12px;}")
          .append(".totals .grand-total{font-size:18px; font-weight:bold; color:#1e293b;}")
          .append(".footer{margin-top:60px; font-size:12px; color:#94a3b8; text-align:center; border-top:1px solid #e2e8f0; padding-top:20px;}")
          .append(".expiry-notice{background:#fef3c7; border:1px solid #f59e0b; border-radius:6px; padding:12px; margin:20px 0; font-size:13px;}")
          .append("</style></head><body>");

        // Header
        sb.append("<div class='header'>")
          .append("<div><div class='estimate-badge'>ESTIMATE</div>")
          .append("<p style='margin-top:8px; color:#64748b;'># ").append(escapeHtml(DocumentNumberUtil.estimateNumber(sale))).append("</p></div>")
          .append("<div style='text-align:right;'><h2 style='margin:0;'>").append(escapeHtml(bizName)).append("</h2>")
          .append("<p style='margin:4px 0; color:#64748b;'>Date: ").append(createdDate).append("</p>")
          .append("</div></div>");

        // Status badge
        sb.append("<div><span class='status-badge status-").append(escapeHtml(sale.getStatus())).append("'>")
          .append(escapeHtml(sale.getStatus())).append("</span></div>");

        // Expiry notice
        if (sale.getEstimateExpiryDate() != null) {
            sb.append("<div class='expiry-notice'>This estimate expires on ")
              .append(sale.getEstimateExpiryDate().toString())
              .append("</div>");
        }

        // Customer info
        if (sale.getCustomer() != null) {
            sb.append("<div style='margin:20px 0;'><strong>").append(escapeHtml(sale.getCustomer().getDisplayName())).append("</strong>");
            if (sale.getCustomer().getPhone() != null) {
                sb.append("<br/>").append(escapeHtml(sale.getCustomer().getPhone()));
            }
            sb.append("</div>");
        }

        // Line items table
        sb.append("<table><thead><tr><th>Item</th><th>Qty</th><th>Price</th><th>Discount</th><th style='text-align:right'>Total</th></tr></thead><tbody>");
        for (SaleLine line : sale.getLines()) {
            sb.append("<tr>")
              .append("<td>").append(escapeHtml(line.getProduct().getNameEn())).append("</td>")
              .append("<td>").append(line.getQuantity().stripTrailingZeros().toPlainString()).append("</td>")
              .append("<td>$").append(line.getUnitPrice().setScale(2).toPlainString()).append("</td>")
              .append("<td>$").append(line.getLineDiscount().setScale(2).toPlainString()).append("</td>")
              .append("<td style='text-align:right'>$").append(line.getLineTotal().setScale(2).toPlainString()).append("</td>")
              .append("</tr>");
        }
        sb.append("</tbody></table>");

        // Totals
        sb.append("<div class='totals'><table>")
          .append("<tr><td>Subtotal</td><td>$").append(sale.getSubtotal().setScale(2).toPlainString()).append("</td></tr>");
        if (sale.getDiscountAmount().compareTo(BigDecimal.ZERO) > 0) {
            sb.append("<tr><td>Discount</td><td>-$").append(sale.getDiscountAmount().setScale(2).toPlainString()).append("</td></tr>");
        }
        if (sale.getDeliveryCharge().compareTo(BigDecimal.ZERO) > 0) {
            sb.append("<tr><td>Delivery</td><td>$").append(sale.getDeliveryCharge().setScale(2).toPlainString()).append("</td></tr>");
        }
        // Only when tax was actually charged. Lines can each carry a different
        // rate, so there is no single "Tax (X%)" to print — the blended rate on
        // the sale is display-only.
        if (sale.getTaxAmount().compareTo(BigDecimal.ZERO) > 0) {
            sb.append("<tr><td>Tax</td><td>$")
              .append(sale.getTaxAmount().setScale(2).toPlainString()).append("</td></tr>");
        }
        sb.append("<tr class='grand-total'><td><strong>Total</strong></td><td><strong>$")
          .append(sale.getGrandTotal().setScale(2).toPlainString()).append("</strong></td></tr>")
          .append("</table></div>");

        // Footer
        sb.append("<div class='footer'>")
          .append("<p>This is an estimate, not an invoice. Prices are valid until the expiry date shown above.</p>")
          .append("<p>").append(escapeHtml(bizName)).append(" — Thank you for your business!</p>")
          .append("</div>");

        sb.append("</body></html>");
        return sb.toString();
    }

    /** 0.1 -> "10", 0.075 -> "7.5" — a fraction as the percentage a receipt prints. */
    private static String formatTaxRate(double fraction) {
        return BigDecimal.valueOf(fraction).movePointRight(2).stripTrailingZeros().toPlainString();
    }

    private String escapeHtml(String value) {
        if (value == null) return "";
        return value.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")
                .replace("\"", "&quot;").replace("'", "&#39;");
    }

    /**
     * Read-time projection of a credit sale's finer-grained status —
     * deliberately NOT a new persisted {@code sales.status} value (that stays
     * DRAFT/HOLD/PAID/VOID/CREDIT/REFUNDED/PARTIALLY_REFUNDED as today).
     * Only populated once a sale has ever been credited
     * ({@code creditIssuedAt != null}); a plain cash sale gets null here.
     * Shared by {@link #toResponse(Sale)} and {@link #receipt(Long)} so the
     * two response shapes can never compute this differently.
     */
    private String computeCreditStatus(Sale sale) {
        if (sale.getCreditIssuedAt() == null) {
            return null;
        }
        String status = sale.getStatus();
        if ("VOID".equals(status)) {
            return "CANCELLED";
        }
        if ("PAID".equals(status)) {
            return "PAID";
        }
        if (!"CREDIT".equals(status)) {
            return null;
        }
        BigDecimal grandTotal = sale.getGrandTotal() == null ? BigDecimal.ZERO : sale.getGrandTotal();
        BigDecimal paidAmount = sale.getPaidAmount() == null ? BigDecimal.ZERO : sale.getPaidAmount();
        BigDecimal remaining = grandTotal.subtract(paidAmount);
        Instant now = Instant.now();
        boolean expired = sale.getCreditExpiresAt() != null && now.isAfter(sale.getCreditExpiresAt());
        boolean overdue = sale.getCreditDueAt() != null && now.isAfter(sale.getCreditDueAt())
                && remaining.compareTo(BigDecimal.ZERO) > 0;
        if (expired) {
            return "EXPIRED";
        }
        if (overdue) {
            return "OVERDUE";
        }
        if (paidAmount.compareTo(BigDecimal.ZERO) > 0) {
            return "PARTIALLY_PAID";
        }
        return "OPEN";
    }

    private SaleDtos.SaleResponse toResponse(Sale sale) {
        SaleDtos.SaleResponse resp = new SaleDtos.SaleResponse();
        resp.setId(sale.getId());
        resp.setInvoiceNumber(displaySaleNumber(sale));
        resp.setBillNumber(sale.getBillNumber());
        resp.setCombinedBillNumber(sale.getCombinedBillNumber());
        resp.setStatus(sale.getStatus());
        // Set currency from business settings
        try {
            var settings = businessSettingsRepository.findFirstByOrderByIdAsc().orElse(null);
            if (settings != null) resp.setCurrency(settings.getCurrency());
        } catch (Exception ex) {
            log.warn("toResponse: failed to resolve currency from business settings for sale {}", sale.getId(), ex);
        }
        resp.setDisplayName(sale.getDisplayName());
        resp.setSubtotal(sale.getSubtotal());
        resp.setDiscountAmount(totalDiscountFor(sale));
        resp.setTaxRate(sale.getTaxRate());
        resp.setTaxAmount(sale.getTaxAmount());
        resp.setGlobalTaxEnabled(sale.isGlobalTaxEnabled());
        resp.setTaxMode(sale.getTaxMode());
        resp.setGrandTotal(sale.getGrandTotal());
        resp.setPaidAmount(sale.getPaidAmount());
        resp.setDeliveryCharge(sale.getDeliveryCharge());
        resp.setOtherCharge(sale.getOtherCharge());
        resp.setDepositAmount(sale.getDepositAmount());
        resp.setNote(sale.getNote());
        resp.setOrderDate(sale.getOrderDate() != null ? sale.getOrderDate().toString() : null);
        resp.setDeliveryDate(sale.getDeliveryDate() != null ? sale.getDeliveryDate().toString() : null);
        resp.setPaymentTerms(sale.getPaymentTerms());
        resp.setCreditDueAt(sale.getCreditDueAt() != null ? sale.getCreditDueAt().toString() : null);
        resp.setCreditExpiresAt(sale.getCreditExpiresAt() != null ? sale.getCreditExpiresAt().toString() : null);
        resp.setCreditStatus(computeCreditStatus(sale));
        resp.setCustomerId(sale.getCustomer() != null ? sale.getCustomer().getId() : null);
        resp.setCustomerName(sale.getCustomer() != null ? firstNonBlank(sale.getCustomer().getDisplayName(), sale.getCustomer().getNameEn(), sale.getCustomer().getNameKm()) : null);
        resp.setRedeemedRewardId(sale.getRedeemedReward() != null ? sale.getRedeemedReward().getId() : null);
        resp.setRedeemedRewardName(sale.getRedeemedReward() != null ? sale.getRedeemedReward().getNameEn() : null);
        resp.setPointsRedeemed(sale.getPointsRedeemed());
        resp.setCustomerLoyaltyPoints(sale.getCustomer() != null ? sale.getCustomer().getLoyaltyPoints() : null);
        resp.setTableId(sale.getTable() != null ? sale.getTable().getId() : null);
        resp.setTableNumber(sale.getTable() != null ? sale.getTable().getTableNumber() : null);
        resp.setCashierName(sale.getCreatedBy() != null ? sale.getCreatedBy().getFullName() : null);
        resp.setShiftId(sale.getShift() != null ? sale.getShift().getId() : null);
        resp.setCreatedAt(sale.getCreatedAt() != null ? sale.getCreatedAt().toString() : null);
        resp.setEndDate(sale.getUpdatedAt() != null ? sale.getUpdatedAt().toString() : null);
        resp.setOrderMode(sale.getOrderMode());
        resp.setOrderSource(sale.getOrderSource());
        resp.setAcceptanceStatus(sale.getAcceptanceStatus());
        resp.setAcceptedAt(sale.getAcceptedAt() != null ? sale.getAcceptedAt().toString() : null);
        resp.setAcceptedByName(sale.getAcceptedBy() != null ? sale.getAcceptedBy().getFullName() : null);
        resp.setRejectedAt(sale.getRejectedAt() != null ? sale.getRejectedAt().toString() : null);
        resp.setRejectedByName(sale.getRejectedBy() != null ? sale.getRejectedBy().getFullName() : null);
        resp.setDeliveryRecipientName(sale.getDeliveryRecipientName());
        resp.setDeliveryPhone(sale.getDeliveryPhone());
        resp.setDeliveryAddress(sale.getDeliveryAddress());
        resp.setDeliveryLandmark(sale.getDeliveryLandmark());
        resp.setDeliveryNote(sale.getDeliveryNote());
        // ── Estimate fields (SaleResponse only) ──
        resp.setEstimateExpiryDate(sale.getEstimateExpiryDate() != null ? sale.getEstimateExpiryDate().toString() : null);
        resp.setEstimateSentAt(sale.getEstimateSentAt() != null ? sale.getEstimateSentAt().toString() : null);
        resp.setEstimateAcceptedAt(sale.getEstimateAcceptedAt() != null ? sale.getEstimateAcceptedAt().toString() : null);
        resp.setEstimateDeclinedAt(sale.getEstimateDeclinedAt() != null ? sale.getEstimateDeclinedAt().toString() : null);
        resp.setEstimateDeclineReason(sale.getEstimateDeclineReason());
        resp.setConvertedFromEstimateId(sale.getConvertedFromEstimateId());
        resp.setIsEstimate(isEstimateStatus(sale.getStatus()));
        resp.setOfflineReceiptRef(sale.getOfflineReceiptRef());
        resp.setClientCreatedAt(sale.getClientCreatedAt() != null ? sale.getClientCreatedAt().toString() : null);
        resp.setSyncedFromOffline(sale.isSyncedFromOffline());
        resp.setOfflineSyncWarning(sale.getOfflineSyncWarning());
        resp.setLines(sale.getLines().stream().map(line -> {
            SaleDtos.SaleLineResponse lr = new SaleDtos.SaleLineResponse();
            lr.setId(line.getId());
            lr.setProductId(line.getProduct().getId());
            lr.setProductNameEn(line.getProduct().getNameEn());
            lr.setProductNameKm(line.getProduct().getNameKm());
            lr.setQuantity(line.getQuantity());
            lr.setUnitPrice(line.getUnitPrice());
            lr.setLineDiscount(line.getLineDiscount());
            lr.setLineTotal(line.getLineTotal());
            lr.setTaxRate(line.getTaxRate());
            lr.setTaxEnabled(line.isTaxEnabled());
            lr.setTaxableAmount(line.getTaxableAmount());
            lr.setTaxAmount(line.getTaxAmount());
            lr.setNote(line.getLineNote());
            lr.setModifierSummary(line.getModifierSummary());
            lr.setModifierData(line.getModifierData());
            lr.setRoundId(line.getRoundId());
            return lr;
        }).collect(Collectors.toList()));
        resp.setPayments(paymentRepository.findBySaleIdOrderByCreatedAtAscIdAsc(sale.getId()).stream().map(payment -> {
            SaleDtos.PaymentSummary summary = new SaleDtos.PaymentSummary();
            summary.setId(payment.getId());
            summary.setMethod(payment.getMethod());
            summary.setAmount(payment.getAmount());
            summary.setStatus(payment.getStatus() != null ? payment.getStatus().name() : null);
            return summary;
        }).collect(Collectors.toList()));
        return resp;
    }

    private String displaySaleNumber(Sale sale) {
        return DocumentNumberUtil.displaySaleNumber(sale);
    }

    @Transactional(readOnly = true)
    public java.util.List<SaleDtos.SaleResponse> listByStatus(String status) {
        return saleRepository.findByStatusOrderByCreatedAtDesc(status).stream()
                .map(this::toResponse)
                .collect(Collectors.toList());
    }

    @Transactional(readOnly = true)
    public java.util.List<SaleDtos.SaleResponse> listAll() {
        return saleRepository.findAllByOrderByCreatedAtDesc().stream()
                .map(this::toResponse)
                .collect(Collectors.toList());
    }

    /** Page size for {@link #listByShift(Long, String, Integer, Integer)} when the caller sends a page but no size. */
    private static final int SHIFT_SALES_DEFAULT_PAGE_SIZE = 20;
    /**
     * Upper bound for one shift-sales page. Generous on purpose: the receipts
     * screen re-fetches everything it has scrolled through in ONE request when
     * the list changes, so this must comfortably exceed a few screens of items.
     */
    private static final int SHIFT_SALES_MAX_PAGE_SIZE = 500;

    @Transactional(readOnly = true)
    public java.util.List<SaleDtos.SaleResponse> listByShift(Long shiftId, String status) {
        return listByShift(shiftId, status, null, null);
    }

    /**
     * The receipts screen's own shift, optionally one page at a time (the
     * screen loads a small first page and fetches more as the cashier
     * scrolls).
     *
     * With neither {@code page} nor {@code size} this is the WHOLE shift's
     * sales, exactly as before — {@link #listByShift(Long, String)}'s other
     * callers rely on that. With either, the same sales come back in the same
     * newest-first order, sliced. {@code id} is the tie-break so two sales
     * with the same {@code createdAt} can't swap places between requests and
     * get skipped or shown twice across pages. A page past the end is simply
     * empty; the response is a plain list, so a short page (fewer than
     * {@code size}) is how the client knows it reached the end.
     */
    @Transactional(readOnly = true)
    public java.util.List<SaleDtos.SaleResponse> listByShift(Long shiftId, String status, Integer page, Integer size) {
        boolean hasStatus = status != null && !status.isBlank();
        java.util.List<Sale> sales;
        if (page == null && size == null) {
            sales = hasStatus
                    ? saleRepository.findByShiftIdAndStatusOrderByCreatedAtDesc(shiftId, status)
                    : saleRepository.findByShiftIdOrderByCreatedAtDesc(shiftId);
        } else {
            int safeSize = Math.min(Math.max(size == null ? SHIFT_SALES_DEFAULT_PAGE_SIZE : size, 1),
                    SHIFT_SALES_MAX_PAGE_SIZE);
            int safePage = Math.max(page == null ? 0 : page, 0);
            Pageable pageable = PageRequest.of(safePage, safeSize,
                    Sort.by(Sort.Order.desc("createdAt"), Sort.Order.desc("id")));
            sales = (hasStatus
                    ? saleRepository.findByShiftIdAndStatus(shiftId, status, pageable)
                    : saleRepository.findByShiftId(shiftId, pageable)).getContent();
        }
        return sales.stream().map(this::toResponse).collect(Collectors.toList());
    }

    /** Open orders with no kitchen ticket yet — see {@link SaleRepository#findAwaitingKitchenTicket()}. */
    @Transactional(readOnly = true)
    public java.util.List<SaleDtos.SaleResponse> listAwaitingKitchenTicket() {
        return scopedToCallersStores(saleRepository.findAwaitingKitchenTicket(), "order awaiting the kitchen").stream()
                .map(this::toResponse)
                .collect(Collectors.toList());
    }

    @Transactional(readOnly = true)
    public java.util.List<SaleDtos.SaleResponse> listFiltered(
            Long shiftId,
            String status,
            Instant dateFrom,
            Instant dateTo,
            String query,
            Long storeFilter) {
        String normalizedStatus = (status == null || status.isBlank()) ? null : status;
        String normalizedQuery = (query == null || query.isBlank()) ? null : query.trim();
        List<Sale> sales = saleRepository.findFiltered(shiftId, normalizedStatus, dateFrom, dateTo).stream()
                .filter(sale -> matchesQuery(sale, normalizedQuery))
                .collect(Collectors.toList());
        sales = limitToOwnStore(sales);
        if (storeScope != null) {
            StoreScopeGuard.ListScope scope = storeScope.listScope(storeFilter, "receipt");
            sales = storeScope.filterRows(scope, sales, SaleService::storeIdOf);
        }
        return sales.stream().map(this::toResponse).collect(Collectors.toList());
    }

    /**
     * Resolve the unit price for a sale line.
     * Priority: 1) explicit unitPrice from request, 2) price list match by customer type, 3) product base price.
     * Also enforces minimum order quantity when a price list rule applies.
     *
     * <p>An explicit price is honoured even when it is <b>zero</b>: a product the
     * store gives away (a free paper cup, a promo item) is legitimately priced at
     * 0, and the POS sends the price it displayed. Previously only a positive
     * value counted as an override, so an explicit 0 fell through to the base
     * price — and when the product's own stored price was also 0 or null the sale
     * was rejected with "No price configured for product", even though the
     * cashier had a completed, correctly-priced cart on screen.
     *
     * <p>A <b>null</b> request price still means "not supplied" and resolves from
     * the price list / base price as before, so this does not change the meaning
     * of omitting the field.
     */
    private BigDecimal resolveUnitPrice(SaleDtos.SaleLineRequest lineReq, Product product, Customer customer) {
        BigDecimal requested = lineReq.getUnitPrice();
        if (requested != null) {
            // Non-negative explicit price — including 0 — is authoritative.
            return requested.max(BigDecimal.ZERO); // explicit override — skip price list
        }
        return resolveCatalogPrice(lineReq, product, customer);
    }

    /**
     * Resolves a line's final unit price (base + modifiers). When {@code lineReq.getUnitPrice()} is explicitly sent
     * (e.g. POS carts where {@code item.unitPrice = product.price + modifierPriceDelta}), modifiers are not added twice;
     * when omitted, server catalog price + modifier deltas are computed.
     */
    private BigDecimal resolveUnitPriceWithModifiers(SaleDtos.SaleLineRequest lineReq, Product product, Customer customer) {
        BigDecimal serverDelta = modifierPriceDelta(product, lineReq.getModifierData(), true);
        if (lineReq.getUnitPrice() != null) {
            return lineReq.getUnitPrice().max(BigDecimal.ZERO);
        }
        return resolveCatalogPrice(lineReq, product, customer).add(serverDelta);
    }

    /** The price the server itself would charge: the customer's price list, else the product's price. */
    private BigDecimal resolveCatalogPrice(SaleDtos.SaleLineRequest lineReq, Product product, Customer customer) {
        if (customer != null) {
            PriceListService.PriceResolution resolution =
                    priceListService.resolvePriceForCustomer(customer, product.getId(), Instant.now());
            if (resolution != null) {
                if (resolution.minimumOrderQty() != null
                        && lineReq.getQuantity().compareTo(resolution.minimumOrderQty()) < 0) {
                    throw new ApiException("Minimum order quantity for " + product.getNameEn()
                            + " is " + resolution.minimumOrderQty().stripTrailingZeros().toPlainString());
                }
                return resolution.price();
            }
        }
        BigDecimal basePrice = product.getPrice();
        if (basePrice == null || basePrice.compareTo(BigDecimal.ZERO) == 0) {
            throw new ApiException("No price configured for product: " + product.getNameEn());
        }
        return basePrice;
    }

    private BigDecimal catalogPriceOrZero(SaleDtos.SaleLineRequest lineReq, Product product, Customer customer) {
        try {
            return resolveCatalogPrice(lineReq, product, customer);
        } catch (ApiException e) {
            // "No price configured" = a product whose catalog price is 0 (sells at 0 freely); a minimum-order error falls back to the base price.
            return product.getPrice() == null ? BigDecimal.ZERO : product.getPrice();
        }
    }

    /**
     * Reprinting a receipt is limited to the current shift or business day for everyone who cannot view reports (a cashier);
     * managers and above (POS_RECEIPTS_REPRINT_ANY) may reprint any receipt. Applies to the receipt view, the PDF and the e-mail.
     */
    private void requireReprintAllowed(Sale sale) {
        if (policyGate == null || policyGate.mayReprintAny()) {
            return;
        }
        boolean today = sale.getCreatedAt() == null || BusinessTime.dateOf(sale.getCreatedAt()).equals(BusinessTime.today());
        boolean onOpenShift = sale.getShift() != null && "OPEN".equals(sale.getShift().getStatus());
        if (today || onOpenShift) {
            return;
        }
        policyGate.require(PolicyGate.Rule.RECEIPT_REPRINT_LIMIT, null, sale.getId(), null, storeIdOf(sale), sale.getId(),
                "reprint of a receipt from " + BusinessTime.dateOf(sale.getCreatedAt()));
    }

    /** A loyalty reward is money off the bill: above the store's limit it needs the same approval as a manual discount. */
    private void enforceRewardDiscount(List<String> tokens, Sale sale, BigDecimal rewardDiscount, BigDecimal subtotal) {
        if (policyGate != null && rewardDiscount != null && rewardDiscount.signum() > 0) {
            policyGate.requireDiscount(rewardDiscount, subtotal, tokens, storeIdOf(sale), sale.getId(), "loyalty reward");
        }
    }

    /**
     * The receipt list: managers and above (POS_RECEIPTS_VIEW_ALL) see every sale; anyone else sees their own store's sales (the store of
     * the bound register, or an active membership) and their own sales. This is enforced from the first release in every
     * mode (the rule is always-enforced); the excess is logged either way.
     */
    private List<Sale> limitToOwnStore(List<Sale> sales) {
        if (policyGate == null || storeAccess == null || policyGate.seesEveryReceipt()) {
            return sales;
        }
        java.util.Set<Long> permitted = storeAccess.permittedStoreIds();
        String me = SecurityUtil.currentUsername();
        List<Sale> own = sales.stream().filter(sale -> {
            Long store = storeIdOf(sale);
            boolean mine = sale.getCreatedBy() != null && me != null && me.equalsIgnoreCase(sale.getCreatedBy().getEmail());
            return mine || (store != null && permitted.contains(store));
        }).collect(Collectors.toList());
        if (own.size() == sales.size()) {
            return sales;
        }
        policyGate.logViolation(PolicyGate.Rule.RECEIPT_LIST_OTHER_STORE, null, null, BigDecimal.valueOf(sales.size() - own.size()),
                (sales.size() - own.size()) + " receipt(s) of another store hidden");
        return policyGate.enforces(PolicyGate.Rule.RECEIPT_LIST_OTHER_STORE) ? own : sales;
    }

    /**
     * A new sale / ticket records its store: the resolution order (bound device -> register -> store first, then the caller's single
     * store, then the only store), else its shift's store; it may stay without one when nobody can say (see HeldTicketService).
     */
    private void assignStoreIfMissing(Sale sale) {
        assignStoreIfMissing(sale, null);
    }

    private void assignStoreIfMissing(Sale sale, Long sentStoreId) {
        if (sale.getStore() != null || storeScope == null) {
            return;
        }
        Store store = storeScope.storeForNewTicket(sentStoreId, "sale");
        if (store == null && sale.getShift() != null) {
            store = sale.getShift().getStore() != null ? sale.getShift().getStore()
                    : sale.getShift().getRegister() == null ? null : sale.getShift().getRegister().getStore();
        }
        sale.setStore(store);
    }

    /** A sale (receipt, bill) of a store the caller may not use: AUDIT logs it, ENFORCE refuses it with 403. A sale with no shift has no store and is not checked. */
    private void requireSaleStoreVisible(Sale sale) {
        if (storeScope == null) {
            return;
        }
        Long store = storeIdOf(sale);
        if (store != null) {
            storeScope.authorize(store, "sale " + sale.getId());
        }
    }

    /** Strict store authorization for per-sale mutations (C-03). */
    private void requireSaleStoreMutable(Sale sale) {
        Long store = storeIdOf(sale);
        if (store == null) {
            return;
        }
        if (storeAccess != null) {
            storeAccess.requireStoreAccess(store);
        } else if (storeScope != null) {
            storeScope.authorize(store, "sale " + sale.getId());
        }
    }

    private static Long storeIdOf(Sale sale) {
        // a receipt belongs to the store of the shift it was made on (as before V176); a ticket with no shift, to the store it was created for
        if (sale.getShift() != null && sale.getShift().getStore() != null) {
            return sale.getShift().getStore().getId();
        }
        return sale.getStore() == null ? null : sale.getStore().getId();
    }

    /**
     * Price override and discount rules of the roles release, applied when a sale is created or edited:
     * <ul>
     *   <li>a typed price that differs from the catalog price - including 0 on a priced product - is a PRICE_OVERRIDE;</li>
     *   <li>line discounts plus the invoice discount above the configured percentage of the gross need DISCOUNT_OVER_LIMIT
     *       (a caller with DISCOUNT_APPLY may discount up to the limit; one without it may not discount at all).</li>
     * </ul>
     * Holding the right, or presenting a one-time approval token bound to the amount, lets the sale through; otherwise it is a
     * violation (logged and allowed in AUDIT mode, refused in ENFORCE mode). See {@link PolicyGate}.
     */
    private void enforcePricingPolicy(SaleDtos.SaleCreateRequest request, Sale sale) {
        if (policyGate == null || securityPolicy == null) {
            return;
        }
        BigDecimal priceDifference = BigDecimal.ZERO;
        BigDecimal gross = BigDecimal.ZERO;
        BigDecimal lineDiscounts = BigDecimal.ZERO;
        for (SaleDtos.SaleLineRequest lr : request.getLines()) {
            Product product = productRepository.findById(lr.getProductId()).orElseThrow(() -> new ApiException("Product not found"));
            BigDecimal catalog = catalogPriceOrZero(lr, product, sale.getCustomer())
                    .add(modifierPriceDelta(product, lr.getModifierData(), false));
            BigDecimal effective = lr.getUnitPrice() != null ? lr.getUnitPrice().max(BigDecimal.ZERO) : catalog;
            if (lr.getUnitPrice() != null && effective.compareTo(catalog) != 0) {
                priceDifference = priceDifference.add(effective.subtract(catalog).abs().multiply(lr.getQuantity()));
            }
            gross = gross.add(effective.multiply(lr.getQuantity()));
            if (lr.getLineDiscount() != null) {
                lineDiscounts = lineDiscounts.add(lr.getLineDiscount());
            }
        }
        Long storeId = storeIdOf(sale);
        if (priceDifference.signum() > 0) {
            policyGate.require(PolicyGate.Rule.PRICE_OVERRIDE, request.getApprovalTokens(), null, priceDifference, storeId, sale.getId(),
                    "typed price differs from catalog");
        }
        BigDecimal discount = lineDiscounts.add(request.getInvoiceDiscount() == null ? BigDecimal.ZERO : request.getInvoiceDiscount());
        if (discount.signum() > 0 && isDiscountReasonRequired()
                && (request.getDiscountReason() == null || request.getDiscountReason().isBlank())) {
            throw new ApiException("A discount reason is required");
        }
        if (discount.signum() > 0 && !policyGate.mayDiscountOverLimit()) {
            boolean withinLimit = policyGate.mayDiscount() && gross.signum() > 0
                    && discount.multiply(new BigDecimal("100")).compareTo(gross.multiply(securityPolicy.discountLimitPercent(storeId))) <= 0;
            if (!withinLimit) {
                policyGate.require(PolicyGate.Rule.DISCOUNT_OVER_LIMIT, request.getApprovalTokens(), null, discount, storeId, sale.getId(),
                        "discount " + discount.setScale(2, RoundingMode.HALF_UP) + " of " + gross.setScale(2, RoundingMode.HALF_UP));
            }
        }
    }

    private boolean isDiscountReasonRequired() {
        BusinessSettings settings = businessSettingsRepository == null
                ? null : businessSettingsRepository.findFirstByOrderByIdAsc().orElse(null);
        return settings != null && settings.isRequireDiscountReason();
    }

    /**
     * Resolves modifier price deltas strictly from the product's server-side
     * {@link ModifierGroup}/{@link ModifierOption} entities (never trusting client
     * JSON {@code priceDelta}, which could otherwise be negative and bypass
     * {@code PRICE_OVERRIDE} / {@code DISCOUNT_OVER_LIMIT}). When {@code enforceRules}
     * is true (online POS sale creation), also validates required groups,
     * single-select constraints, and option ownership.
     */
    private BigDecimal modifierPriceDelta(Product product, String modifierDataJson, boolean enforceRules) {
        List<ModifierGroup> activeGroups = (product == null || product.getModifierGroups() == null)
                ? List.of()
                : product.getModifierGroups().stream().filter(ModifierGroup::isActive).toList();
        Map<Long, ModifierGroup> groupByOptionId = new java.util.HashMap<>();
        Map<Long, ModifierOption> optionById = new java.util.HashMap<>();
        for (ModifierGroup group : activeGroups) {
            if (group.getOptions() == null) {
                continue;
            }
            for (ModifierOption option : group.getOptions()) {
                if (option.isActive() && option.getId() != null) {
                    optionById.put(option.getId(), option);
                    groupByOptionId.put(option.getId(), group);
                }
            }
        }

        BigDecimal total = BigDecimal.ZERO;
        Map<Long, Long> selectedCountByGroup = new java.util.HashMap<>();
        java.util.Set<String> seenPairs = new java.util.HashSet<>();

        if (modifierDataJson != null && !modifierDataJson.isBlank()) {
            try {
                JsonNode node = MODIFIER_MAPPER.readTree(modifierDataJson);
                if (node.isArray()) {
                    for (JsonNode entry : node) {
                        Long optionId = entry.hasNonNull("optionId") && entry.get("optionId").canConvertToLong()
                                ? entry.get("optionId").asLong() : null;
                        Long reqGroupId = entry.hasNonNull("groupId") && entry.get("groupId").canConvertToLong()
                                ? entry.get("groupId").asLong() : null;
                        ModifierOption option = optionId == null ? null : optionById.get(optionId);
                        ModifierGroup ownerGroup = optionId == null ? null : groupByOptionId.get(optionId);
                        boolean groupMismatch = ownerGroup != null && reqGroupId != null && !reqGroupId.equals(ownerGroup.getId());
                        if (option == null || ownerGroup == null || groupMismatch) {
                            if (enforceRules) {
                                throw new ApiException("Invalid modifier option for "
                                        + (product == null ? "product" : product.getNameEn()));
                            }
                            continue;
                        }
                        String pairKey = ownerGroup.getId() + ":" + option.getId();
                        if (!seenPairs.add(pairKey)) {
                            if (enforceRules) {
                                throw new ApiException("Duplicate modifier option for " + product.getNameEn());
                            }
                            continue;
                        }
                        selectedCountByGroup.merge(ownerGroup.getId(), 1L, Long::sum);
                        if (option.getPriceDelta() != null) {
                            total = total.add(option.getPriceDelta());
                        }
                    }
                }
            } catch (ApiException e) {
                throw e;
            } catch (Exception e) {
                if (enforceRules) {
                    throw new ApiException("Invalid modifier selection data");
                }
                log.warn("Could not parse modifierData for pricing: {}", e.getMessage());
            }
        }

        if (enforceRules) {
            for (ModifierGroup group : activeGroups) {
                long count = selectedCountByGroup.getOrDefault(group.getId(), 0L);
                if (group.isRequired() && count == 0) {
                    throw new ApiException("\"" + group.getNameEn() + "\" is required for " + product.getNameEn());
                }
                if (!group.isMultiSelect() && count > 1) {
                    throw new ApiException("\"" + group.getNameEn() + "\" allows only one selection");
                }
            }
        }
        return total;
    }

    /**
     * Enforce credit hold flag and credit limit before allowing a credit sale.
     * A customer with creditLimit = 0 is treated as "unlimited credit".
     */
    private void enforceCreditLimit(Customer customer, BigDecimal additionalAmount) {
        if (customer == null) return;
        if (customer.isCreditHold()) {
            throw new ApiException("Customer is on credit hold — new credit sales are blocked");
        }
        BigDecimal limit = customer.getCreditLimit() == null ? BigDecimal.ZERO : customer.getCreditLimit();
        if (limit.compareTo(BigDecimal.ZERO) > 0) {
            BigDecimal current = customer.getCreditBalance() == null ? BigDecimal.ZERO : customer.getCreditBalance();
            if (current.add(additionalAmount).compareTo(limit) > 0) {
                throw new ApiException("CREDIT_LIMIT_EXCEEDED: adding "
                        + additionalAmount.setScale(2, RoundingMode.HALF_UP)
                        + " would exceed credit limit of " + limit.setScale(2, RoundingMode.HALF_UP));
            }
        }
    }

    private boolean matchesQuery(Sale sale, String query) {
        if (query == null) {
            return true;
        }
        String needle = query.toLowerCase(Locale.ROOT);
        if (containsIgnoreCase(sale.getSaleNumber(), needle)) {
            return true;
        }
        // the number the sale is SHOWN under (it carries the year of the sale's creation): a document is found by what it says
        if (containsIgnoreCase(displaySaleNumber(sale), needle)) {
            return true;
        }
        if (sale.getId() != null && sale.getId().toString().contains(query)) {
            return true;
        }
        if (sale.getCreatedBy() != null && containsIgnoreCase(sale.getCreatedBy().getFullName(), needle)) {
            return true;
        }
        return sale.getCustomer() != null && containsIgnoreCase(sale.getCustomer().getNameEn(), needle);
    }

    private BigDecimal safeAmount(BigDecimal value) {
        return value == null || value.compareTo(BigDecimal.ZERO) < 0 ? BigDecimal.ZERO : value;
    }

    private boolean containsIgnoreCase(String value, String needleLower) {
        return value != null && value.toLowerCase(Locale.ROOT).contains(needleLower);
    }

    private LocalDate parseDate(String rawDate) {
        if (rawDate == null || rawDate.isBlank()) {
            return null;
        }
        try {
            return LocalDate.parse(rawDate.trim());
        } catch (Exception ex) {
            throw new ApiException("Invalid date value");
        }
    }

    private LocalDate parseDateOrDefault(String rawDate, LocalDate fallback) {
        LocalDate parsed = parseDate(rawDate);
        return parsed != null ? parsed : fallback;
    }

    private String resolvePaymentTerms(String requestedTerms, Customer customer) {
        String normalized = trimToNull(requestedTerms);
        if (normalized != null) {
            return normalized;
        }
        return customer != null ? trimToNull(customer.getPaymentTerms()) : null;
    }

    private String trimToNull(String value) {
        if (value == null) {
            return null;
        }
        String trimmed = value.trim();
        return trimmed.isEmpty() ? null : trimmed;
    }

    private String firstNonBlank(String... values) {
        for (String value : values) {
            if (value != null && !value.isBlank()) {
                return value;
            }
        }
        return null;
    }

    private void ensureEditable(Sale sale) {
        // Sale edits are intentionally allowed from the admin transaction forms.
        // Payment, refund, and ledger history remains attached for audit.
    }

    /**
     * The shift that RECEIVES this payment/refund: the cashier's own shift on the register they are operating -
     * never the ticket's original {@code sale.shift}, which only records where the sale was created. A ticket
     * made on John's shift and paid at Mary's register belongs, drawer-wise, to Mary's shift.
     *
     * <p>With {@code require_shift_for_sales} ON (the default) no receiving shift is an error. With it OFF a
     * cashier with no open shift may still take payments; those carry no shift and therefore no drawer events
     * (legacy behaviour, documented in docs/SHIFT_REGISTER_PHASE1.md).
     */
    private Shift resolveShiftForSaleProcessing(Sale sale) {
        User actor = userRepository.findByEmail(SecurityUtil.currentUsername())
                .orElseThrow(() -> new ApiException("User not found"));
        // The sale's original store: its shift's own store, else that shift's register's store; unknown stays null (no
        // single-store guess here - that would only decide whether a receiving shift "matches" a store nobody recorded).
        Store originalStore = shiftStore(sale.getShift());
        Long expectedStoreId = originalStore == null ? null : originalStore.getId();
        // A QR / waiter order has no shift yet, but it has a store (its table's): the money should go to a shift of that store.
        Long orderStoreId = originalStore == null ? SaleStores.idOf(sale) : null;
        Shift receiving = null;
        if (orderStoreId != null) {
            // prefer the caller's open shift of the order's store; a lookup that finds none (or is ambiguous) yields null here
            receiving = ShiftResolver.resolveReceivingShift(shiftRepository, actor, orderStoreId, false);
        }
        if (receiving == null) {
            receiving = ShiftResolver.resolveReceivingShift(shiftRepository, actor, expectedStoreId, true);
            if (receiving != null && orderStoreId != null) {
                requireReceivingShiftOfOrderStore(sale, receiving, orderStoreId);
            }
        }
        if (receiving != null) {
            // resolve -> lock -> revalidate: the payment, refund or repayment about to be written is pinned to a
            // shift that is still OPEN, so a concurrent close cannot finalize without it.
            return ShiftResolver.lockForReceiving(shiftRepository, receiving);
        }
        if (isShiftRequiredForSales(sale)) {
            throw new ApiException("Open a shift before processing sales");
        }
        return null;
    }

    /**
     * The payment of an order that carries a store (a QR / waiter order, a table's bill) lands in a shift of THAT store. A shift of
     * another store is logged as {@code STORE_SCOPE_VIOLATION} in AUDIT mode and refused with 403 in ENFORCE mode.
     */
    private void requireReceivingShiftOfOrderStore(Sale sale, Shift receiving, Long orderStoreId) {
        Store shiftStore = shiftStore(receiving);
        if (shiftStore == null || orderStoreId.equals(shiftStore.getId()) || policyGate == null) {
            return;
        }
        String detail = "payment of order " + sale.getId() + " (store " + orderStoreId + ") goes to shift " + receiving.getId() + " of store " + shiftStore.getId();
        policyGate.logViolationDurably(PolicyGate.Rule.STORE_SCOPE_VIOLATION, orderStoreId, sale.getId(), null, detail);
        if (policyGate.enforces(PolicyGate.Rule.STORE_SCOPE_VIOLATION)) {
            throw new org.springframework.security.access.AccessDeniedException("The payment must go to a shift of the table's store");
        }
    }

    /** True when the shop has exactly one store (then a sale with no store still belongs to it). */
    private boolean storeScopeSingle() {
        return storeRepository.count() == 1;
    }

    private boolean isShiftRequiredForSales(Sale sale) {
        if (settingsResolver != null) {
            return settingsResolver.requireShift(sale == null ? null : storeIdOf(sale));
        }
        return businessSettingsRepository.findFirstByOrderByIdAsc()
                .map(BusinessSettings::isRequireShiftForSales)
                .orElse(true);
    }

    static String normalizePaymentMethod(String rawMethod) {
        if (rawMethod == null || rawMethod.isBlank()) {
            throw new ApiException("Payment method is required");
        }
        String method = rawMethod.trim().toUpperCase(Locale.US);
        return switch (method) {
            case "KHQR", "ABA_KHQR" -> "KHQR";
            case "ABA", "ABA_PAY" -> "ABA";
            case "WING" -> "WING";
            case "ACLEDA" -> "ACLEDA";
            case "TRUE_MONEY", "TRUEMONEY" -> "TRUE_MONEY";
            case "CHECK", "CHEQUE" -> "CHECK";
            case "CARD", "CREDIT_CARD", "DEBIT_CARD" -> "CARD";
            case "BANK_TRANSFER" -> "BANK_TRANSFER";
            case "OTHER" -> "OTHER";
            case "CASH" -> "CASH";
            default -> throw new ApiException("Unsupported payment method: " + rawMethod);
        };
    }

    static Payment.PaymentMethod toPaymentEnum(String method) {
        return switch (normalizePaymentMethod(method)) {
            case "KHQR" -> Payment.PaymentMethod.KHQR;
            case "ABA" -> Payment.PaymentMethod.ABA;
            case "WING" -> Payment.PaymentMethod.WING;
            case "ACLEDA" -> Payment.PaymentMethod.ACLEDA;
            case "TRUE_MONEY" -> Payment.PaymentMethod.TRUE_MONEY;
            case "CHECK" -> Payment.PaymentMethod.CHECK;
            case "CARD" -> Payment.PaymentMethod.CARD;
            case "BANK_TRANSFER" -> Payment.PaymentMethod.BANK_TRANSFER;
            case "OTHER" -> Payment.PaymentMethod.OTHER;
            default -> Payment.PaymentMethod.CASH;
        };
    }

    /**
     * A payment is booked to the store of the shift that received it, else the store of the sale's own shift. With neither
     * the store is unknown and stays null: no store is ever picked just because it comes first.
     */
    private Store paymentStore(Shift receivingShift, Sale sale) {
        Store store = shiftStore(receivingShift);
        return store != null ? store : shiftStore(sale.getShift());
    }

    /** A shift's own store, else its register's store (a shift opened before shifts carried a store); null when neither. */
    private Store shiftStore(Shift shift) {
        if (shift == null) {
            return null;
        }
        if (shift.getStore() != null) {
            return shift.getStore();
        }
        return shift.getRegister() != null ? shift.getRegister().getStore() : null;
    }

    /**
     * The store a sale's stock is deducted from / restored to: the store of the shift (or, for a shift opened before
     * stores were stamped on shifts, of its register). With no such source, the only unambiguous answer is a
     * single-store installation; with several stores the mutation is rejected rather than landing in "the first" one.
     */
    private Store resolveSaleInventoryStore(Sale sale) {
        return resolveSaleInventoryStore(sale, null);
    }

    private Store resolveSaleInventoryStore(Sale sale, Shift pendingShift) {
        // The rule itself lives in InventoryStoreResolver so delivery notes apply exactly the same one.
        return InventoryStoreResolver.resolve(sale, pendingShift, storeRepository);
    }

    /**
     * The store for a read-only stock-availability lookup on a draft: the one {@link InventoryStoreResolver} would give,
     * or null when it cannot be known unambiguously (no shift store, several stores). The caller skips the optional
     * check then; stock that is actually taken is always checked against a strictly resolved store.
     */
    private Store storeOfOrderForAvailabilityCheck(Sale sale) {
        if (sale.getStore() != null) {
            return sale.getStore();
        }
        if (sale.getShift() == null && sale.getTable() != null) {
            return sale.getTable().getStore();
        }
        return null;
    }

    private Store resolveSaleStoreForAvailabilityCheck(Sale sale) {
        try {
            return resolveSaleInventoryStore(sale);
        } catch (ApiException e) {
            return null;
        }
    }

    /**
     * Package-private (not private) so {@link HeldTicketService#upsert} can
     * call this too — a held ticket's discount is entered/edited through
     * that method, not through {@link #create}/{@link #update}, but still
     * needs the same {@code SaleDiscount} audit row (read by the Discount
     * report) that those two already create.
     *
     * @param reason human-readable label (e.g. a named catalog Discount's
     *     nameEn) for this specific application — null for a manually-typed
     *     amount. See {@link SaleDtos.SaleCreateRequest#getDiscountReason()}.
     */
    void persistInvoiceDiscount(Sale sale, BigDecimal discount, String reason) {
        sale.getDiscounts().clear();
        if (discount == null || discount.compareTo(BigDecimal.ZERO) <= 0)
            return;
        SaleDiscount d = new SaleDiscount();
        d.setSale(sale);
        d.setDiscountType("INVOICE");
        d.setAmount(discount);
        d.setReason(reason);
        sale.getDiscounts().add(d);
        saleDiscountRepository.save(d);
    }

    private BigDecimal calculateRefundAmount(Sale sale, SaleDtos.RefundRequest request) {
        if (request.getLines() == null || request.getLines().isEmpty()) {
            return BigDecimal.ZERO;
        }
        BigDecimal total = BigDecimal.ZERO;
        java.util.Map<Long, SaleLine> saleLines = sale.getLines().stream()
                .collect(Collectors.toMap(SaleLine::getId, line -> line));
        for (SaleDtos.RefundLineRequest lineRequest : request.getLines()) {
            SaleLine line = saleLines.get(lineRequest.getSaleLineId());
            if (line == null) {
                throw new ApiException("Refund line not found on sale");
            }
            if (lineRequest.getQuantity().compareTo(line.getQuantity()) > 0) {
                throw new ApiException("Refund quantity exceeds sold quantity");
            }
            BigDecimal alreadyRefunded = line.getRefundedQuantity() == null ? BigDecimal.ZERO : line.getRefundedQuantity();
            BigDecimal refundableQty = line.getQuantity().subtract(alreadyRefunded);
            if (lineRequest.getQuantity().compareTo(refundableQty) > 0) {
                throw new ApiException("Refund quantity exceeds remaining sold quantity");
            }
            total = total.add(refundValueOfUnits(line, alreadyRefunded, lineRequest.getQuantity()));
        }
        return total;
    }

    /**
     * What returning {@code quantity} more units of {@code line} pays back:
     * the same share of what the customer actually paid for the line — its
     * frozen taxable amount (after its part of any invoice discount or
     * reward) plus its frozen tax. Nothing here reads the product or the
     * Global Tax switch, so a rate changed since the sale can't change a
     * refund.
     *
     * <p>Priced as the difference between the rounded value of everything
     * returned so far and of everything returned before this call, so however
     * a line is returned — all at once or a unit at a time — the refunds add
     * up to exactly what the line cost.
     */
    private BigDecimal refundValueOfUnits(SaleLine line, BigDecimal alreadyRefunded, BigDecimal quantity) {
        BigDecimal paidForLine = TaxCalculator.lineGross(line);
        BigDecimal soldQuantity = line.getQuantity();
        BigDecimal throughThisReturn = paidForLine.multiply(alreadyRefunded.add(quantity))
                .divide(soldQuantity, 2, RoundingMode.HALF_UP);
        BigDecimal throughEarlierReturns = paidForLine.multiply(alreadyRefunded)
                .divide(soldQuantity, 2, RoundingMode.HALF_UP);
        return throughThisReturn.subtract(throughEarlierReturns);
    }

    private BigDecimal refundedQuantityForLine(SaleLine line, Sale sale) {
        return line.getRefundedQuantity() == null ? BigDecimal.ZERO : line.getRefundedQuantity();
    }

    private BigDecimal totalRefundedAmount(Sale sale) {
        return paymentRepository.findBySaleIdOrderByCreatedAtAscIdAsc(sale.getId()).stream()
                .map(Payment::getAmount)
                .filter(amount -> amount != null && amount.compareTo(BigDecimal.ZERO) < 0)
                .map(BigDecimal::abs)
                .reduce(BigDecimal.ZERO, BigDecimal::add);
    }

    /**
     * Rebuilds the combined bill view for a "Pay Bill"/credit settlement,
     * looked up by the {@code billNumber} every Sale it covered was stamped
     * with (see {@link #stampBillNumber}) — the Receipts screen otherwise
     * only ever showed those Sales as separate TKT rows sharing a label,
     * never the bill as a whole the way it was shown right after paying.
     *
     * <p>Deliberately does NOT reuse {@link DiningSessionService#buildOpenBill}/
     * {@code billableSales} — those hard-filter to {@code status == "HOLD"}
     * (i.e. still-unpaid), so calling them here on already-PAID/CREDIT
     * Sales would silently return an empty bill instead of erroring. This
     * aggregates every non-VOID Sale sharing the number instead, whatever
     * its settled status.
     *
     * <p>A stamped bill is homogeneous in practice — settled via one
     * {@link #settleBillableSales} (cash/card) or one credit loop
     * ({@link #creditDiningSessionBill}) call, never a mix of both — so
     * {@code paymentType} is derived from whichever status the underlying
     * Sales actually carry, and only that half of {@link
     * DiningSessionDtos.BillDetailResponse}'s fields gets populated.
     */
    @Transactional(readOnly = true)
    public DiningSessionDtos.BillDetailResponse getBillByNumber(String billNumber) {
        List<Sale> sales = saleRepository.findByBillNumberOrderByIdAsc(billNumber).stream()
                .filter(sale -> !"VOID".equals(sale.getStatus()))
                .toList();
        if (sales.isEmpty()) {
            throw new ApiException("Bill not found: " + billNumber);
        }

        requireSaleStoreVisible(sales.get(0));
        BillAggregate agg = aggregateSales(sales);
        Sale first = sales.get(0);
        var settings = businessSettingsRepository.findAll().stream().findFirst().orElse(null);

        DiningSessionDtos.BillDetailResponse resp = new DiningSessionDtos.BillDetailResponse();
        resp.setBillNumber(billNumber);
        resp.setTableId(first.getTable() == null ? null : first.getTable().getId());
        resp.setTableNumber(first.getTable() == null ? null : first.getTable().getTableNumber());
        resp.setSaleIds(agg.saleIds);
        resp.setItems(agg.items);
        resp.setTickets(agg.tickets);
        resp.setSubtotal(agg.subtotal);
        resp.setDiscountAmount(ticketsDiscount(agg.tickets));
        resp.setTaxAmount(agg.taxAmount);
        resp.setGrandTotal(agg.grandTotal);
        resp.setPaidAmount(agg.paidAmount);
        resp.setCurrency(settings != null ? settings.getCurrency() : null);
        applyBillSettlementFields(resp, first, agg);
        return resp;
    }

    /**
     * Combined-multi-table counterpart to {@link #getBillByNumber} — looked
     * up by {@code combinedBillNumber} instead (see {@link
     * #stampCombinedBillNumber}), and additionally groups the sales back out
     * by table into {@link DiningSessionDtos.BillDetailResponse#getTableSections()}
     * so a combined bill re-viewed later renders with the same per-table
     * "TABLE V2 / TABLE V1" grouping it originally printed with, not a flat
     * list that loses which items came from which table.
     */
    @Transactional(readOnly = true)
    public DiningSessionDtos.BillDetailResponse getCombinedBillByNumber(String combinedBillNumber) {
        List<Sale> sales = saleRepository.findByCombinedBillNumberOrderByIdAsc(combinedBillNumber).stream()
                .filter(sale -> !"VOID".equals(sale.getStatus()))
                .toList();
        if (sales.isEmpty()) {
            throw new ApiException("Bill not found: " + combinedBillNumber);
        }

        requireSaleStoreVisible(sales.get(0));
        BillAggregate agg = aggregateSales(sales);
        Sale first = sales.get(0);
        var settings = businessSettingsRepository.findAll().stream().findFirst().orElse(null);

        DiningSessionDtos.BillDetailResponse resp = new DiningSessionDtos.BillDetailResponse();
        resp.setBillNumber(combinedBillNumber);
        resp.setTableId(first.getTable() == null ? null : first.getTable().getId());
        resp.setTableNumber(first.getTable() == null ? null : first.getTable().getTableNumber());
        resp.setSaleIds(agg.saleIds);
        resp.setItems(agg.items);
        resp.setTickets(agg.tickets);
        resp.setSubtotal(agg.subtotal);
        resp.setDiscountAmount(ticketsDiscount(agg.tickets));
        resp.setTaxAmount(agg.taxAmount);
        resp.setGrandTotal(agg.grandTotal);
        resp.setPaidAmount(agg.paidAmount);
        resp.setCurrency(settings != null ? settings.getCurrency() : null);
        resp.setTableSections(buildTableSections(sales));
        applyBillSettlementFields(resp, first, agg);
        return resp;
    }

    /** Per-Sale accumulation shared by {@link #getBillByNumber}/{@link #getCombinedBillByNumber}/{@link #buildTableSections} — sums every Sale in [sales] into one aggregate (items/tickets/totals/credit-vs-paid), whatever its table. */
    private static final class BillAggregate {
        final List<DiningSessionDtos.BillItem> items = new ArrayList<>();
        final List<DiningSessionDtos.BillTicketSummary> tickets = new ArrayList<>();
        final List<Long> saleIds = new ArrayList<>();
        BigDecimal subtotal = BigDecimal.ZERO;
        BigDecimal taxAmount = BigDecimal.ZERO;
        BigDecimal grandTotal = BigDecimal.ZERO;
        BigDecimal paidAmount = BigDecimal.ZERO;
        boolean isCredit = false;
        Instant latestSettledAt = null;
    }

    private BillAggregate aggregateSales(List<Sale> sales) {
        BillAggregate agg = new BillAggregate();
        for (Sale sale : sales) {
            agg.saleIds.add(sale.getId());
            List<DiningSessionDtos.BillItem> ticketItems = new ArrayList<>();
            for (SaleLine line : sale.getLines()) {
                DiningSessionDtos.BillItem item = new DiningSessionDtos.BillItem();
                item.setSaleId(sale.getId());
                item.setSaleNumber(sale.getSaleNumber());
                item.setOrderSource(sale.getOrderSource());
                item.setProductId(line.getProduct() == null ? null : line.getProduct().getId());
                item.setProductNameEn(line.getProduct() == null ? null : line.getProduct().getNameEn());
                item.setQuantity(line.getQuantity());
                item.setUnitPrice(line.getUnitPrice());
                item.setLineTotal(line.getLineTotal());
                item.setModifierSummary(line.getModifierSummary());
                item.setNote(line.getLineNote());
                agg.items.add(item);
                ticketItems.add(item);
            }
            agg.subtotal = agg.subtotal.add(nullToZeroBigDecimal(sale.getSubtotal()));
            agg.taxAmount = agg.taxAmount.add(nullToZeroBigDecimal(sale.getTaxAmount()));
            agg.grandTotal = agg.grandTotal.add(nullToZeroBigDecimal(sale.getGrandTotal()));
            agg.paidAmount = agg.paidAmount.add(nullToZeroBigDecimal(sale.getPaidAmount()));
            boolean saleIsCredit = "CREDIT".equals(sale.getStatus());
            agg.isCredit = agg.isCredit || saleIsCredit;
            Instant settledAt = saleIsCredit ? sale.getCreditIssuedAt() : sale.getPaidAt();
            if (settledAt != null && (agg.latestSettledAt == null || settledAt.isAfter(agg.latestSettledAt))) {
                agg.latestSettledAt = settledAt;
            }

            DiningSessionDtos.BillTicketSummary ticket = new DiningSessionDtos.BillTicketSummary();
            ticket.setSaleId(sale.getId());
            ticket.setSaleNumber(sale.getSaleNumber());
            ticket.setItems(ticketItems);
            ticket.setSubtotal(nullToZeroBigDecimal(sale.getSubtotal()));
            ticket.setDiscountAmount(totalDiscountFor(sale));
            ticket.setTaxAmount(nullToZeroBigDecimal(sale.getTaxAmount()));
            ticket.setGrandTotal(nullToZeroBigDecimal(sale.getGrandTotal()));
            agg.tickets.add(ticket);
        }
        return agg;
    }

    /** Groups [sales] back out by the dining session (table) each was placed under, one {@link DiningSessionDtos.TableBillSection} per table, in order of first appearance — see {@link #getCombinedBillByNumber}. */
    private List<DiningSessionDtos.TableBillSection> buildTableSections(List<Sale> sales) {
        java.util.LinkedHashMap<Long, List<Sale>> bySession = new java.util.LinkedHashMap<>();
        for (Sale sale : sales) {
            Long key = sale.getDiningSession() != null ? sale.getDiningSession().getId() : -sale.getId();
            bySession.computeIfAbsent(key, k -> new ArrayList<>()).add(sale);
        }
        List<DiningSessionDtos.TableBillSection> sections = new ArrayList<>();
        for (List<Sale> tableSales : bySession.values()) {
            BillAggregate agg = aggregateSales(tableSales);
            Sale first = tableSales.get(0);
            DiningSessionDtos.TableBillSection section = new DiningSessionDtos.TableBillSection();
            section.setSessionId(first.getDiningSession() == null ? null : first.getDiningSession().getId());
            section.setTableId(first.getTable() == null ? null : first.getTable().getId());
            section.setTableNumber(first.getTable() == null ? null : first.getTable().getTableNumber());
            section.setBillNumber(first.getBillNumber());
            section.setSaleIds(agg.saleIds);
            section.setItems(agg.items);
            section.setTickets(agg.tickets);
            section.setSubtotal(agg.subtotal);
            section.setTaxAmount(agg.taxAmount);
            section.setGrandTotal(agg.grandTotal);
            sections.add(section);
        }
        return sections;
    }

    private void applyBillSettlementFields(DiningSessionDtos.BillDetailResponse resp, Sale first, BillAggregate agg) {
        // Whose bill this was — meaningful regardless of PAID vs CREDIT (a
        // table sale never requires a customer either way), so it's set
        // once here rather than only inside the CREDIT branch below, where
        // it always meant "who owes this debt" but a PAID bill can just as
        // easily already have a customer attached from whenever its orders
        // were created.
        Customer customer = first.getCustomer();
        resp.setCustomerId(customer == null ? null : customer.getId());
        resp.setCustomerName(customer == null ? null : customer.getNameEn());
        if (agg.isCredit) {
            resp.setPaymentType("CREDIT");
            resp.setDueAt(first.getCreditDueAt() == null ? null : first.getCreditDueAt().toString());
            resp.setCreditedAt(agg.latestSettledAt == null ? null : agg.latestSettledAt.toString());
        } else {
            resp.setPaymentType("PAID");
            resp.setPaidAt(agg.latestSettledAt == null ? null : agg.latestSettledAt.toString());
            List<DiningSessionDtos.BillPaymentLine> payments = new ArrayList<>();
            for (Long saleId : agg.saleIds) {
                for (Payment payment : paymentRepository.findBySaleIdOrderByCreatedAtAscIdAsc(saleId)) {
                    DiningSessionDtos.BillPaymentLine line = new DiningSessionDtos.BillPaymentLine();
                    line.setMethod(payment.getMethod());
                    line.setAmount(payment.getAmount());
                    payments.add(line);
                }
            }
            resp.setPayments(payments);
        }
    }

    private static BigDecimal nullToZeroBigDecimal(BigDecimal value) {
        return value == null ? BigDecimal.ZERO : value;
    }

    /**
     * Total discount to DISPLAY for [sale]. {@link Sale#getDiscountAmount()}
     * alone is now sufficient on both a regular (non-held) sale and a held
     * ticket (HeldTicketService#upsert) — {@code recalculateTotals} sets it
     * equal to {@link Sale#getInvoiceDiscount()} there too (see that
     * method's doc comment), the same convention {@code create}/{@code
     * update} already use. Do NOT add {@link Sale#getInvoiceDiscount()} on
     * top of this — it's already folded into {@code discountAmount} for
     * every sale, so doing so would double-count a held ticket's discount.
     */
    private static BigDecimal totalDiscountFor(Sale sale) {
        return nullToZeroBigDecimal(sale.getDiscountAmount());
    }

    @Transactional(readOnly = true)
    public com.kaknnea.pos.dto.ReceiptDtos.ReceiptResponse receipt(Long id) {
        Sale sale = saleRepository.findById(id).orElseThrow(() -> new ApiException("Sale not found"));
        requireSaleStoreVisible(sale);
        requireReprintAllowed(sale);
        var settings = businessSettingsRepository.findAll().stream().findFirst().orElse(null);
        com.kaknnea.pos.dto.ReceiptDtos.ReceiptResponse resp = new com.kaknnea.pos.dto.ReceiptDtos.ReceiptResponse();
        if (settings != null) {
            resp.setBusinessName(settings.getBusinessName());
            resp.setAddress(settings.getAddress());
            resp.setPhone(settings.getPhone());
            resp.setWebsite(settings.getWebsite());
            resp.setCurrency(settings.getCurrency());
            resp.setFooter(settings.getReceiptFooter());
            resp.setLogoUrl(settings.getLogoUrl());
        }
        if (settingsResolver != null) {
            // the receipt uses the SALE'S store: its own name / address / phone / tax-id line / footer, else the company's
            SettingsResolver.ReceiptHeader header = settingsResolver.receiptHeader(SaleStores.idOf(sale));
            if (header.businessName() != null) resp.setBusinessName(header.businessName());
            if (header.address() != null) resp.setAddress(header.address());
            if (header.phone() != null) resp.setPhone(header.phone());
            if (header.footer() != null) resp.setFooter(header.footer());
            resp.setTaxIdLine(header.taxIdLine());
            if (SaleStores.idOf(sale) == null && policyGate != null && storeScopeSingle() == false) {
                // a sale whose store is not known (several stores): the company header is used, and it is logged
                policyGate.logNoticeDurably(PolicyGate.Rule.RECEIPT_HEADER_WITHOUT_STORE, null,
                        "receipt of sale " + sale.getId() + " has no store: company header used");
            }
        }
        resp.setSaleId(sale.getId());
        resp.setSaleNumber(displaySaleNumber(sale));
        if (sale.getVoidedAt() != null) {
            // a completed sale voided by a full refund reads REFUNDED; the receipt also says it was a void, why, and who approved
            resp.setVoided(true);
            resp.setVoidedAt(sale.getVoidedAt().toString());
            resp.setVoidReason(sale.getVoidReason());
            resp.setVoidedBy(sale.getVoidedBy() == null ? null : displayName(sale.getVoidedBy()));
            resp.setVoidApprover(sale.getVoidApprover() == null ? null : displayName(sale.getVoidApprover()));
        }
        resp.setShiftId(sale.getShift() != null ? sale.getShift().getId() : null);
        resp.setStoreId(sale.getShift() != null && sale.getShift().getStore() != null ? sale.getShift().getStore().getId() : null);
        resp.setStoreName(sale.getShift() != null && sale.getShift().getStore() != null ? sale.getShift().getStore().getName() : null);
        resp.setCreatedAt(sale.getCreatedAt() != null ? sale.getCreatedAt().toString() : null);
        resp.setCashierName(sale.getCreatedBy() != null ? sale.getCreatedBy().getFullName() : null);
        if (sale.getCustomer() != null) {
            resp.setCustomerName(sale.getCustomer().getNameEn());
            resp.setCustomerPhone(sale.getCustomer().getPhone());
            resp.setCustomerLoyaltyPoints(sale.getCustomer().getLoyaltyPoints());
            resp.setPointsEarned(loyaltyService.pointsEarnedForSale(sale.getId()));
        }
        resp.setRedeemedRewardName(sale.getRedeemedReward() != null ? sale.getRedeemedReward().getNameEn() : null);
        resp.setPointsRedeemed(sale.getPointsRedeemed());
        if (sale.getTable() != null) {
            resp.setTableId(sale.getTable().getId());
            resp.setTableNumber(sale.getTable().getTableNumber());
        }
        resp.setOrderMode(sale.getOrderMode());
        resp.setDeliveryRecipientName(sale.getDeliveryRecipientName());
        resp.setDeliveryPhone(sale.getDeliveryPhone());
        resp.setDeliveryAddress(sale.getDeliveryAddress());
        resp.setDeliveryLandmark(sale.getDeliveryLandmark());
        resp.setDeliveryNote(sale.getDeliveryNote());
        resp.setSubtotal(sale.getSubtotal());
        resp.setTaxAmount(sale.getTaxAmount());
        resp.setTaxBreakdown(TaxCalculator.breakdownByRate(sale.getLines()).stream().map(bucket -> {
            com.kaknnea.pos.dto.ReceiptDtos.TaxBreakdownRow row = new com.kaknnea.pos.dto.ReceiptDtos.TaxBreakdownRow();
            row.setRate(bucket.rate());
            row.setTaxable(bucket.taxable());
            row.setTax(bucket.tax());
            return row;
        }).collect(Collectors.toList()));
        resp.setDiscountAmount(totalDiscountFor(sale));
        resp.setDeliveryCharge(sale.getDeliveryCharge());
        resp.setOtherCharge(sale.getOtherCharge());
        resp.setTotal(sale.getGrandTotal());
        resp.setPaidAmount(sale.getPaidAmount());
        resp.setChangeAmount(sale.getChangeAmount());
        resp.setRefundedAmount(totalRefundedAmount(sale));
        resp.setStatus(sale.getStatus());
        resp.setCreditDueAt(sale.getCreditDueAt() != null ? sale.getCreditDueAt().toString() : null);
        resp.setCreditExpiresAt(sale.getCreditExpiresAt() != null ? sale.getCreditExpiresAt().toString() : null);
        resp.setCreditStatus(computeCreditStatus(sale));
        resp.setRemainingBalance(sale.getGrandTotal() != null && sale.getPaidAmount() != null
                ? sale.getGrandTotal().subtract(sale.getPaidAmount()) : null);
        resp.setExchangeRateKhr(sale.getExchangeRateKhr());
        resp.setQrImageData(buildQrImageData(sale.getId(), 180));
        applyReceiptBalanceSummary(resp, sale);
        resp.setLines(sale.getLines().stream().map(line -> {
            com.kaknnea.pos.dto.ReceiptDtos.ReceiptLine rl = new com.kaknnea.pos.dto.ReceiptDtos.ReceiptLine();
            rl.setSaleLineId(line.getId());
            rl.setNameEn(line.getProduct().getNameEn());
            rl.setNameKm(line.getProduct().getNameKm());
            rl.setQty(line.getQuantity());
            if (line.getProduct().getSaleUnit() != null) {
                rl.setUnitSymbol(line.getProduct().getSaleUnit().getSymbol());
            }
            rl.setUnitPrice(line.getUnitPrice());
            rl.setModifierAmount(modifierPriceDelta(line.getProduct(), line.getModifierData(), false));
            rl.setLineTotal(line.getLineTotal());
            rl.setRefundedQty(refundedQuantityForLine(line, sale));
            rl.setModifierSummary(line.getModifierSummary());
            rl.setTaxRate(line.getTaxRate());
            rl.setTaxAmount(line.getTaxAmount());
            return rl;
        }).collect(java.util.stream.Collectors.toList()));
        resp.setPayments(paymentRepository.findBySaleIdOrderByCreatedAtAscIdAsc(sale.getId()).stream().map(payment -> {
            com.kaknnea.pos.dto.ReceiptDtos.ReceiptPayment receiptPayment = new com.kaknnea.pos.dto.ReceiptDtos.ReceiptPayment();
            receiptPayment.setMethod(payment.getMethod());
            receiptPayment.setAmount(payment.getAmount());
            return receiptPayment;
        }).collect(Collectors.toList()));
        return resp;
    }

    private void applyReceiptBalanceSummary(com.kaknnea.pos.dto.ReceiptDtos.ReceiptResponse resp, Sale sale) {
        Customer customer = sale.getCustomer();
        if (customer == null) {
            return;
        }

        BigDecimal saleTotal = sale.getGrandTotal() == null ? BigDecimal.ZERO : sale.getGrandTotal();
        BigDecimal paidAmount = sale.getPaidAmount() == null ? BigDecimal.ZERO : sale.getPaidAmount();
        BigDecimal saleBalance = saleTotal.subtract(paidAmount).max(BigDecimal.ZERO);

        BigDecimal accountBalance = creditAccountRepository.findByCustomerId(customer.getId())
                .map(CustomerCreditAccount::getBalance)
                .orElse(customer.getCreditBalance());
        if (accountBalance == null) {
            accountBalance = BigDecimal.ZERO;
        }

        BigDecimal oldBalance = accountBalance;
        BigDecimal totalBalance = accountBalance;
        if (saleBalance.compareTo(BigDecimal.ZERO) > 0) {
            if ("CREDIT".equalsIgnoreCase(sale.getStatus()) && accountBalance.compareTo(saleBalance) >= 0) {
                oldBalance = accountBalance.subtract(saleBalance);
            } else {
                totalBalance = accountBalance.add(saleBalance);
            }
        }

        resp.setOldBalance(oldBalance.max(BigDecimal.ZERO));
        resp.setTotalBalance(totalBalance.max(BigDecimal.ZERO));
    }

    @Transactional(readOnly = true)
    public byte[] invoicePdf(Long id, Boolean thermal) {
        return pdfService.renderHtmlToPdf(invoiceHtml(id, thermal));
    }

    /** The HTML behind {@link #invoicePdf}: the A4 invoice, or the 80 mm slip when {@code thermal}; both carry the SALE'S store header. */
    @Transactional(readOnly = true)
    public String invoiceHtml(Long id, Boolean thermal) {
        var receipt = receipt(id);
        return (thermal != null && thermal)
                ? generateThermalReceiptHtml(receipt)
                : generateStandardInvoiceHtml(receipt);
    }

    private String generateStandardInvoiceHtml(com.kaknnea.pos.dto.ReceiptDtos.ReceiptResponse receipt) {
        String qrImage = buildQrImageData(receipt.getSaleId(), 160);
        String currency = receipt.getCurrency();
        String symbol = currencySymbol(currency);
        BigDecimal total = receipt.getTotal() == null ? BigDecimal.ZERO : receipt.getTotal();
        BigDecimal paid = receipt.getPaidAmount() == null ? BigDecimal.ZERO : receipt.getPaidAmount();
        BigDecimal balance = total.subtract(paid).max(BigDecimal.ZERO);
        boolean saleReceipt = paid.compareTo(BigDecimal.ZERO) > 0 && paid.compareTo(total) >= 0;
        String invoiceNo = receipt.getSaleNumber() == null || receipt.getSaleNumber().isBlank()
                ? String.valueOf(receipt.getSaleId())
                : receipt.getSaleNumber();
        String documentTitle = saleReceipt ? "SALE RECEIPT" : "INVOICE";
        String customerLabel = saleReceipt ? "SOLD TO" : "BILL TO";
        String numberLabel = saleReceipt ? "SALE RECEIPT#" : "INVOICE#";
        String invoiceDate = formatInvoiceDate(receipt.getCreatedAt());
        StringBuilder html = new StringBuilder();
        html.append("<!DOCTYPE html><html><head><meta charset='UTF-8'/><style>")
                .append("@page{size:A4;margin:0;}*{box-sizing:border-box;}")
                // Printer output must be pure black on white — no grey/blue-grey
                // accent colors, which render faded/low-contrast on real
                // printers even though they read fine as a screen hierarchy.
                .append("body{margin:0;background:#fff;font-family:'Noto Sans Khmer','KhmerFallback',Arial,sans-serif;font-size:12px;line-height:1.65;color:#000;}")
                .append(".page{position:relative;width:210mm;min-height:297mm;padding:24mm 18mm 18mm;background:#fff;}")
                .append(".header-table{width:100%;border-collapse:collapse;margin-bottom:30mm;}")
                .append(".header-table td{border:0;padding:0;vertical-align:top;}")
                .append(".business{font-size:15px;font-weight:700;color:#000;margin-bottom:4px;}")
                .append(".muted,.business-lines{color:#000;font-size:11px;line-height:1.55;}")
                .append(".logo{text-align:right;color:#000;font-size:28px;font-weight:700;line-height:1;}")
                .append(".intro-table{width:100%;border-collapse:collapse;margin-bottom:24mm;}")
                .append(".intro-table td{border:0;padding:0;vertical-align:top;}")
                .append("h1{margin:0 0 10px;color:#000;font-size:18px;font-weight:700;letter-spacing:.01em;}")
                .append(".label,.meta-table th{color:#000;font-weight:700;text-transform:uppercase;}")
                .append(".bill-name{margin-top:3px;color:#000;font-weight:600;}")
                .append(".meta-table{width:72mm;margin:13px 0 0 auto;border-collapse:collapse;}")
                .append(".meta-table th{width:28mm;text-align:left;padding:1px 8px 1px 0;font-size:10px;line-height:1.45;}")
                .append(".meta-table td{padding:1px 0;color:#000;font-weight:600;line-height:1.45;}")
                .append(".line-table{width:100%;border-collapse:collapse;margin-bottom:12mm;}")
                .append(".line-table thead{background:#fff;color:#000;border-bottom:2px solid #000;}")
                .append(".line-table th{padding:6px 7px;text-align:left;font-size:10px;font-weight:700;text-transform:uppercase;}")
                .append(".line-table td{padding:8px 7px;vertical-align:top;color:#000;border:0;line-height:1.7;}")
                .append(".num{text-align:right;white-space:nowrap;}")
                .append(".item strong{font-weight:600;}")
                .append(".item .modifiers{display:block;color:#000;font-size:9.5px;font-style:italic;margin-top:2px;}")
                .append(".after-lines{width:100%;border-collapse:collapse;margin-bottom:16mm;}")
                .append(".after-lines td{border:0;padding:0;vertical-align:top;}")
                .append(".message{width:86mm;margin-top:6mm;padding-top:9mm;border-top:1px dashed #000;color:#000;font-size:10px;line-height:1.55;}")
                .append(".totals-table{width:78mm;margin-left:auto;border-collapse:collapse;}")
                .append(".totals-table td{border:0;padding:2px 0;color:#000;line-height:1.35;}")
                .append(".totals-table .amount{text-align:right;color:#000;font-weight:700;white-space:nowrap;padding-left:10mm;}")
                .append(".totals-table .balance-label,.totals-table .balance-amount{padding-top:9px;border-top:1px dashed #000;color:#000;font-weight:700;}")
                .append(".totals-table .balance-amount{color:#000;font-size:16px;}")
                .append(".payment-summary{clear:both;margin:8mm 0 10mm;padding:5mm 0;border-top:1px dashed #000;border-bottom:1px dashed #000;}")
                .append(".section-title{margin-bottom:4mm;color:#000;font-size:10px;font-weight:700;text-transform:uppercase;}")
                .append(".payment-grid{width:100%;border-collapse:collapse;margin-bottom:4mm;}")
                .append(".payment-grid td{width:33.33%;border:0;padding:0 5mm 0 0;vertical-align:top;}")
                .append(".payment-grid span{display:block;color:#000;font-size:9px;font-weight:700;text-transform:uppercase;}")
                .append(".payment-grid strong{display:block;color:#000;font-weight:700;}")
                .append(".payments-table{width:100%;border-collapse:collapse;}")
                .append(".payments-table thead{background:#fff;color:#000;border-bottom:2px solid #000;}")
                .append(".payments-table th{padding:5px 7px;text-align:left;font-size:10px;font-weight:700;text-transform:uppercase;}")
                .append(".payments-table td{padding:5px 7px;border-top:1px solid #000;color:#000;}")
                .append(".tax-summary{margin-top:14mm;}")
                .append(".tax-title{color:#000;font-weight:700;font-size:10px;margin-bottom:4px;}")
                .append(".tax-head,.tax-row{display:grid;grid-template-columns:1fr 1fr 1fr;gap:10px;padding:5px 7px;text-align:right;}")
                .append(".tax-head{background:#fff;color:#000;font-weight:700;border-bottom:2px solid #000;}")
                .append(".qr{margin-top:12mm;text-align:center;color:#000;}")
                .append(".qr img{width:95px;height:95px;}")
                .append(".page-footer{position:absolute;left:0;right:0;bottom:10mm;text-align:center;color:#000;font-size:10px;}")
                .append("</style></head><body>")
                .append("<main class='page'>")
                .append("<table class='header-table'><tr><td>")
                .append("<div class='business'>").append(escapeHtml(nullToEmpty(receipt.getBusinessName()))).append("</div>")
                .append("<div class='business-lines'>")
                .append("<div>").append(escapeHtml(nullToEmpty(receipt.getAddress()))).append("</div>")
                .append("<div>").append(escapeHtml(nullToEmpty(receipt.getPhone()))).append("</div>")
                .append(receipt.getTaxIdLine() == null || receipt.getTaxIdLine().isBlank() ? ""
                        : "<div>" + escapeHtml(receipt.getTaxIdLine()) + "</div>")
                .append("</div></td><td></td></tr></table>")
                .append("<table class='intro-table'><tr><td>")
                .append("<h1>").append(documentTitle).append("</h1>")
                .append("<div class='label'>").append(customerLabel).append("</div>")
                .append("<div class='bill-name'>").append(escapeHtml(nullToEmpty(receipt.getCustomerName()))).append("</div>");
        if (receipt.getCustomerPhone() != null && !receipt.getCustomerPhone().isBlank()) {
            html.append("<div class='muted'>").append(escapeHtml(receipt.getCustomerPhone())).append("</div>");
        }
        if (receipt.getDeliveryAddress() != null && !receipt.getDeliveryAddress().isBlank()) {
            html.append("<div class='muted'>").append(escapeHtml(receipt.getDeliveryAddress())).append("</div>");
        }
        html.append("</td><td>")
                .append("<table class='meta-table'>")
                .append("<tr><th>").append(numberLabel).append("</th><td>").append(escapeHtml(invoiceNo)).append("</td></tr>")
                .append("<tr><th>DATE</th><td>").append(invoiceDate).append("</td></tr>");
        if (saleReceipt) {
            html.append("<tr><th>PAID</th><td>").append(symbol).append(formatMoney(paid, currency)).append("</td></tr>");
        } else {
            String dueDateText = (receipt.getCreditDueAt() != null && !receipt.getCreditDueAt().isBlank())
                    ? formatInvoiceDate(receipt.getCreditDueAt())
                    : invoiceDate;
            html.append("<tr><th>DUE DATE</th><td>").append(escapeHtml(dueDateText)).append("</td></tr>");
        }
        if (receipt.getTableNumber() != null && !receipt.getTableNumber().isBlank()) {
            html.append("<tr><th>TABLE</th><td>").append(escapeHtml(receipt.getTableNumber())).append("</td></tr>");
        }
        html.append("</table></td></tr></table>")
                .append("<table class='line-table'><thead><tr><th>ITEM</th><th class='num'>QTY</th><th>UNIT</th><th class='num'>RATE</th><th class='num'>AMOUNT</th></tr></thead><tbody>");
        if (receipt.getLines() != null) {
            for (var line : receipt.getLines()) {
                String name = buildItemName(line.getNameKm(), line.getNameEn());
                html.append("<tr><td class='item'><strong>").append(escapeHtml(name)).append("</strong>");
                BigDecimal modifierAmount = line.getModifierAmount() == null ? BigDecimal.ZERO : line.getModifierAmount();
                if (modifierAmount.compareTo(BigDecimal.ZERO) != 0) {
                    BigDecimal basePrice = (line.getUnitPrice() == null ? BigDecimal.ZERO : line.getUnitPrice())
                            .subtract(modifierAmount);
                    html.append("<span class='modifiers'>Base: ").append(symbol).append(formatMoney(basePrice, currency))
                            .append(" + Modifier: ").append(symbol).append(formatMoney(modifierAmount, currency))
                            .append("</span>");
                }
                if (line.getModifierSummary() != null && !line.getModifierSummary().isBlank()) {
                    html.append("<span class='modifiers'>").append(escapeHtml(line.getModifierSummary())).append("</span>");
                }
                html.append("</td>")
                        .append("<td class='num'>").append(formatQuantity(line.getQty())).append("</td>")
                        .append("<td>").append(escapeHtml(line.getUnitSymbol())).append("</td>")
                        .append("<td class='num'>").append(symbol).append(formatMoney(line.getUnitPrice(), currency)).append("</td>")
                        .append("<td class='num'>").append(symbol).append(formatMoney(line.getLineTotal(), currency))
                        .append("</td></tr>");
            }
        }
        html.append("</tbody></table>")
                .append("<table class='after-lines'><tr><td><div class='message'>Thank you for your business!</div></td><td>")
                .append("<table class='totals-table'>")
                .append("<tr><td>SUBTOTAL</td><td class='amount'>").append(symbol).append(formatMoney(receipt.getSubtotal(), currency)).append("</td></tr>");
        if (receipt.getDiscountAmount() != null && receipt.getDiscountAmount().compareTo(BigDecimal.ZERO) > 0) {
            html.append("<tr><td>DISCOUNT</td><td class='amount'>-")
                    .append(symbol).append(formatMoney(receipt.getDiscountAmount(), currency)).append("</td></tr>");
        }
        if (receipt.getTaxAmount() != null && receipt.getTaxAmount().compareTo(BigDecimal.ZERO) > 0) {
            html.append("<tr><td>TAX</td><td class='amount'>")
                    .append(symbol).append(formatMoney(receipt.getTaxAmount(), currency)).append("</td></tr>");
        }
        if (receipt.getDeliveryCharge() != null && receipt.getDeliveryCharge().compareTo(BigDecimal.ZERO) > 0) {
            html.append("<tr><td>SHIPPING</td><td class='amount'>")
                    .append(symbol).append(formatMoney(receipt.getDeliveryCharge(), currency)).append("</td></tr>");
        }
        if (receipt.getOtherCharge() != null && receipt.getOtherCharge().compareTo(BigDecimal.ZERO) > 0) {
            html.append("<tr><td>EXTRA CHARGE</td><td class='amount'>")
                    .append(symbol).append(formatMoney(receipt.getOtherCharge(), currency)).append("</td></tr>");
        }
        html.append("<tr><td>TOTAL</td><td class='amount'>").append(symbol).append(formatMoney(total, currency)).append("</td></tr>")
                .append("<tr><td>").append(saleReceipt ? "AMOUNT PAID" : "PAYMENT RECEIVED").append("</td><td class='amount'>").append(symbol).append(formatMoney(paid, currency)).append("</td></tr>");
        if (receipt.getOldBalance() != null && receipt.getOldBalance().compareTo(BigDecimal.ZERO) > 0) {
            html.append("<tr><td>OLD BALANCE</td><td class='amount'>")
                    .append(symbol).append(formatMoney(receipt.getOldBalance(), currency)).append("</td></tr>");
        }
        if (receipt.getTotalBalance() != null && receipt.getTotalBalance().compareTo(BigDecimal.ZERO) > 0) {
            html.append("<tr><td>TOTAL BALANCE</td><td class='amount'>")
                    .append(symbol).append(formatMoney(receipt.getTotalBalance(), currency)).append("</td></tr>");
        }
        html.append("<tr><td class='balance-label'>BALANCE DUE</td><td class='balance-amount amount'>").append(symbol).append(formatMoney(balance, currency)).append("</td></tr>")
                .append("</table></td></tr></table>");
        appendExchangeRateLine(html, receipt.getExchangeRateKhr(), currency, total);
        appendStandardPaymentSummary(html, receipt, symbol, currency, saleReceipt, invoiceDate);
        appendLoyaltySummaryTable(html, receipt);
        if (receipt.getTaxAmount() != null && receipt.getTaxAmount().compareTo(BigDecimal.ZERO) > 0) {
            html.append("<section class='tax-summary'><div class='tax-title'>Tax summary</div>")
                    .append("<div class='tax-head'><span>Rate</span><span>VAT</span><span>Net</span></div>");
            // One row per rate actually charged, from the sale's frozen line tax
            // — a mixed order (10% coffee, 5% beer, untaxed cake) can't be
            // summarised as one row against the whole subtotal.
            List<com.kaknnea.pos.dto.ReceiptDtos.TaxBreakdownRow> breakdown =
                    receipt.getTaxBreakdown() == null ? List.of() : receipt.getTaxBreakdown();
            for (var row : breakdown) {
                html.append("<div class='tax-row'><span>").append(formatTaxRate(row.getRate())).append("%</span><span>")
                        .append(symbol).append(formatMoney(row.getTax(), currency))
                        .append("</span><span>").append(symbol).append(formatMoney(row.getTaxable(), currency)).append("</span></div>");
            }
            html.append("</section>");
        }
        if (receipt.getFooter() != null && !receipt.getFooter().isBlank()) {
            html.append("<div class='message'>").append(escapeHtml(receipt.getFooter())).append("</div>");
        }
        if (qrImage != null) {
            html.append("<div class='qr'>")
                    .append("<img src='").append(qrImage).append("' />")
                    .append("<div>Scan to view ").append(saleReceipt ? "sale receipt" : "invoice").append("</div>")
                    .append("</div>");
        }
        html.append("<footer class='page-footer'>Page 1 of 1</footer>")
                .append("</main></body></html>");
        return html.toString();
    }

    /**
     * The number the 80 mm slip prints. Today it prints the sale id; that stays for every store on the current format. A sale numbered by
     * its own store (a prefix) prints that full number, like every other document.
     */
    private String thermalInvoiceNo(com.kaknnea.pos.dto.ReceiptDtos.ReceiptResponse receipt) {
        String number = receipt.getSaleNumber();
        boolean storeNumbered = number != null && !number.isBlank() && !number.matches("(?i)(INV|SALE|SR|TKT|TICKET)-.*");
        return storeNumbered ? escapeHtml(number) : String.valueOf(receipt.getSaleId());
    }

    private String generateThermalReceiptHtml(com.kaknnea.pos.dto.ReceiptDtos.ReceiptResponse receipt) {
        String qrImage = buildQrImageData(receipt.getSaleId(), 120);
        String currency = receipt.getCurrency();
        String symbol = currencySymbol(currency);
        StringBuilder html = new StringBuilder();
        html.append("<!DOCTYPE html><html><head><meta charset='UTF-8'/><style>")
                .append("@page { size: 80mm auto; margin: 0; }")
                .append("body { font-family: 'Noto Sans Khmer','KhmerFallback',sans-serif; font-size: 10px; line-height: 1.45; width: 80mm; margin: 0 auto; padding: 5mm; color: #000; }")
                .append(".center { text-align: center; }")
                .append(".bold { font-weight: bold; }")
                .append(".line { border-top: 1px dashed #000; margin: 3px 0; }")
                .append(".row { display: flex; justify-content: space-between; margin: 2px 0; }")
                .append(".total { font-size: 12px; font-weight: bold; }")
                .append("table { width: 100%; border-collapse: collapse; }")
                .append("th, td { padding: 2px 0; text-align: left; font-size: 10px; }")
                .append("th { font-weight: bold; }")
                .append("td.num, th.num { text-align: right; }")
                .append(".modifiers { display: block; font-size: 9px; font-style: italic; color: #000; }")
                .append("</style></head><body>");

        // Header
        html.append("<div class='center bold'>")
                .append(escapeHtml(nullToEmpty(receipt.getBusinessName()))).append("<br/>")
                .append(escapeHtml(nullToEmpty(receipt.getAddress()))).append("<br/>")
                .append(escapeHtml(nullToEmpty(receipt.getPhone()))).append("<br/>")
                .append(receipt.getTaxIdLine() == null || receipt.getTaxIdLine().isBlank() ? ""
                        : escapeHtml(receipt.getTaxIdLine()) + "<br/>")
                .append("</div>")
                .append("<div class='line'></div>");

        // Invoice info
        String dateTime = "";
        if (receipt.getCreatedAt() != null) {
            try {
                java.time.Instant instant = java.time.Instant.parse(receipt.getCreatedAt());
                dateTime = java.time.ZonedDateTime.ofInstant(instant, BusinessTime.ZONE)
                        .format(java.time.format.DateTimeFormatter.ofPattern("dd/MM/yyyy HH:mm"));
            } catch (java.time.format.DateTimeParseException ex) {
                try {
                    dateTime = java.time.LocalDateTime.parse(receipt.getCreatedAt())
                            .format(java.time.format.DateTimeFormatter.ofPattern("dd/MM/yyyy HH:mm"));
                } catch (java.time.format.DateTimeParseException ignored) {
                    dateTime = receipt.getCreatedAt();
                }
            }
        }
        html.append("<div class='center'>")
                .append("វិក្កយបត្រលេខ / Invoice #").append(thermalInvoiceNo(receipt)).append("<br/>")
                .append(dateTime)
                .append("</div>")
                .append("<div class='line'></div>");
        if (receipt.getCashierName() != null || receipt.getShiftId() != null || receipt.getStoreName() != null) {
            html.append("<div class='center'>")
                    .append(nullToEmpty(receipt.getCashierName()))
                    .append(receipt.getShiftId() != null ? " • Shift #" + receipt.getShiftId() : "")
                    .append(receipt.getStoreName() != null ? " • " + receipt.getStoreName() : "")
                    .append("</div><div class='line'></div>");
        }
        if (receipt.getTableNumber() != null && !receipt.getTableNumber().isBlank()) {
            html.append("<div class='center bold'>Table: ")
                    .append(escapeHtml(receipt.getTableNumber()))
                    .append("</div><div class='line'></div>");
        }

        // Items
        html.append("<table><thead><tr>")
                .append("<th>Item</th>")
                .append("<th class='num'>Qty</th>")
                .append("<th class='num'>Price</th>")
                .append("<th class='num'>Total</th>")
                .append("</tr></thead><tbody>");
        if (receipt.getLines() != null) {
            for (var line : receipt.getLines()) {
                String itemName = buildItemName(line.getNameKm(), line.getNameEn());
                html.append("<tr>")
                        .append("<td>").append(itemName);
                BigDecimal modifierAmount = line.getModifierAmount() == null ? BigDecimal.ZERO : line.getModifierAmount();
                if (modifierAmount.compareTo(BigDecimal.ZERO) != 0) {
                    BigDecimal basePrice = (line.getUnitPrice() == null ? BigDecimal.ZERO : line.getUnitPrice())
                            .subtract(modifierAmount);
                    html.append("<span class='modifiers'>Base: ").append(symbol).append(formatMoney(basePrice, currency))
                            .append(" + Modifier: ").append(symbol).append(formatMoney(modifierAmount, currency))
                            .append("</span>");
                }
                if (line.getModifierSummary() != null && !line.getModifierSummary().isBlank()) {
                    html.append("<span class='modifiers'>").append(escapeHtml(line.getModifierSummary())).append("</span>");
                }
                html.append("</td>")
                        .append("<td class='num'>").append(line.getQty()).append("</td>")
                        .append("<td class='num'>").append(formatMoney(line.getUnitPrice(), currency)).append("</td>")
                        .append("<td class='num'>").append(formatMoney(line.getLineTotal(), currency)).append("</td>")
                        .append("</tr>");
            }
        }
        html.append("</tbody></table>");

        html.append("<div class='line'></div>");

        // Totals
        html.append("<div class='row'>")
                .append("  <span>សរុបរង / Subtotal:</span>")
                .append("  <span>").append(symbol).append(formatMoney(receipt.getSubtotal(), currency))
                .append("</span>")
                .append("</div>");

        if (receipt.getDiscountAmount() != null
                && receipt.getDiscountAmount().compareTo(java.math.BigDecimal.ZERO) > 0) {
            html.append("<div class='row'>")
                    .append("  <span>បញ្ចុះតម្លៃ / Discount:</span>")
                    .append("  <span>-").append(symbol).append(formatMoney(receipt.getDiscountAmount(), currency))
                    .append("</span>")
                    .append("</div>");
        }

        if (receipt.getTaxAmount() != null && receipt.getTaxAmount().compareTo(java.math.BigDecimal.ZERO) > 0) {
            html.append("<div class='row'>")
                    .append("  <span>ពន្ធ / Tax:</span>")
                    .append("  <span>").append(symbol).append(formatMoney(receipt.getTaxAmount(), currency))
                    .append("</span>")
                    .append("</div>");
        }

        html.append("<div class='line'></div>");
        html.append("<div class='row total'>")
                .append("  <span>សរុប / TOTAL:</span>")
                .append("  <span>").append(symbol).append(formatMoney(receipt.getTotal(), currency)).append("</span>")
                .append("</div>");

        appendThermalExchangeRateLines(html, receipt.getExchangeRateKhr(), currency, receipt.getTotal());

        appendPaymentSummary(html, receipt, symbol, currency);
        appendLoyaltySummaryRows(html, receipt, symbol, currency);

        // Footer
        String footer = receipt.getFooter();
        if (footer != null && !footer.isEmpty()) {
            html.append("<div class='line'></div>")
                    .append("<div class='center'>").append(footer).append("</div>");
        }

        if (qrImage != null) {
            html.append("<div class='line'></div>")
                    .append("<div class='center'>")
                    .append("<img src='").append(qrImage).append("' width='120' height='120' />")
                    .append("<div>Scan to view invoice</div>")
                    .append("</div>");
        }

        html.append("<div class='center' style='margin-top: 5mm;'>")
                .append("អរគុណ! / Thank You!")
                .append("</div>");

        html.append("</body></html>");
        return html.toString();
    }

    /**
     * True once there's anything loyalty-related worth printing on this
     * receipt — same "any of these non-empty" convention as the Flutter
     * POS's {@code ReceiptViewModel.hasLoyaltyActivity}, kept in sync by
     * hand since the two live in separate codebases/languages. A walk-in
     * sale (no customer) always has {@code customerLoyaltyPoints == null}
     * and renders nothing here.
     */
    private boolean hasLoyaltyActivity(com.kaknnea.pos.dto.ReceiptDtos.ReceiptResponse receipt) {
        return receipt.getCustomerLoyaltyPoints() != null
                && (receipt.getPointsEarned() > 0 || receipt.getPointsRedeemed() > 0);
    }

    /** A4/PDF invoice's loyalty section — same {@code .totals-table} row style as the totals above it, English-only to match the rest of that document. */
    private void appendLoyaltySummaryTable(StringBuilder html, com.kaknnea.pos.dto.ReceiptDtos.ReceiptResponse receipt) {
        if (!hasLoyaltyActivity(receipt)) {
            return;
        }
        html.append("<table class='totals-table' style='margin-top:6px;'>");
        if (receipt.getRedeemedRewardName() != null && receipt.getPointsRedeemed() > 0) {
            html.append("<tr><td>REWARD REDEEMED</td><td class='amount'>")
                    .append(escapeHtml(receipt.getRedeemedRewardName())).append(" (-").append(receipt.getPointsRedeemed())
                    .append(")</td></tr>");
        }
        if (receipt.getPointsEarned() > 0) {
            html.append("<tr><td>POINTS EARNED</td><td class='amount'>+")
                    .append(receipt.getPointsEarned()).append("</td></tr>");
        }
        html.append("<tr><td>LOYALTY POINTS BALANCE</td><td class='amount'>")
                .append(receipt.getCustomerLoyaltyPoints()).append("</td></tr>")
                .append("</table>");
    }

    /** Backend-rendered thermal-HTML receipt's loyalty section — same bilingual Khmer/English `.row`/`.line` convention as the rest of this method, matching the exact wording the Flutter POS's ESC/POS receipt already uses (receipt_labels.dart). */
    private void appendLoyaltySummaryRows(StringBuilder html,
            com.kaknnea.pos.dto.ReceiptDtos.ReceiptResponse receipt,
            String symbol,
            String currency) {
        if (!hasLoyaltyActivity(receipt)) {
            return;
        }
        html.append("<div class='line'></div>");
        if (receipt.getRedeemedRewardName() != null && receipt.getPointsRedeemed() > 0) {
            html.append("<div class='row'>")
                    .append("  <span>រង្វាន់ដែលបានប្តូរ / Reward Redeemed:</span>")
                    .append("  <span>").append(escapeHtml(receipt.getRedeemedRewardName()))
                    .append(" (-").append(receipt.getPointsRedeemed()).append(")</span>")
                    .append("</div>");
        }
        if (receipt.getPointsEarned() > 0) {
            html.append("<div class='row'>")
                    .append("  <span>ពិន្ទុទទួលបាន / Points Earned:</span>")
                    .append("  <span>+").append(receipt.getPointsEarned()).append("</span>")
                    .append("</div>");
        }
        html.append("<div class='row'>")
                .append("  <span>សមតុល្យថ្មី / Updated Balance:</span>")
                .append("  <span>").append(receipt.getCustomerLoyaltyPoints()).append("</span>")
                .append("</div>");
    }

    private void appendPaymentSummary(StringBuilder html,
            com.kaknnea.pos.dto.ReceiptDtos.ReceiptResponse receipt,
            String symbol,
            String currency) {
        BigDecimal total = receipt.getTotal() == null ? BigDecimal.ZERO : receipt.getTotal();
        BigDecimal paid = receipt.getPaidAmount() == null ? BigDecimal.ZERO : receipt.getPaidAmount();
        BigDecimal balance = total.subtract(paid);
        BigDecimal change = receipt.getChangeAmount() == null ? paid.subtract(total) : receipt.getChangeAmount();

        html.append("<div style='margin-top:6px;'>")
                .append("<div>Paid: ").append(symbol).append(formatMoney(paid, currency)).append("</div>");
        if (receipt.getPayments() != null && !receipt.getPayments().isEmpty()) {
            html.append("<div>Payments:</div>");
            for (var payment : receipt.getPayments()) {
                html.append("<div>")
                        .append(payment.getMethod())
                        .append(": ")
                        .append(payment.getAmount().compareTo(BigDecimal.ZERO) < 0 ? "-" : "")
                        .append(symbol)
                        .append(formatMoney(payment.getAmount().abs(), currency))
                        .append("</div>");
            }
        }
        if (receipt.getRefundedAmount() != null && receipt.getRefundedAmount().compareTo(BigDecimal.ZERO) > 0) {
            html.append("<div>Refunded: ").append(symbol).append(formatMoney(receipt.getRefundedAmount(), currency)).append("</div>");
        }
        if (receipt.getOldBalance() != null) {
            html.append("<div>Old Balance: ").append(symbol).append(formatMoney(receipt.getOldBalance(), currency)).append("</div>");
        }
        if (receipt.getTotalBalance() != null) {
            html.append("<div>Total Balance: ").append(symbol).append(formatMoney(receipt.getTotalBalance(), currency)).append("</div>");
        }

        if (balance.compareTo(BigDecimal.ZERO) > 0) {
            html.append("<div>Balance: ").append(symbol).append(formatMoney(balance, currency)).append("</div>");
        }
        if (change.compareTo(BigDecimal.ZERO) > 0) {
            html.append("<div>Change: ").append(symbol).append(formatMoney(change, currency)).append("</div>");
        }
        if (receipt.getStatus() != null) {
            html.append("<div>Status: ").append(receipt.getStatus()).append("</div>");
        }
        html.append("</div>");
    }

    private void appendStandardPaymentSummary(StringBuilder html,
            com.kaknnea.pos.dto.ReceiptDtos.ReceiptResponse receipt,
            String symbol,
            String currency,
            boolean saleReceipt,
            String invoiceDate) {
        BigDecimal paid = receipt.getPaidAmount() == null ? BigDecimal.ZERO : receipt.getPaidAmount();
        boolean hasPayments = receipt.getPayments() != null && !receipt.getPayments().isEmpty();
        if (paid.compareTo(BigDecimal.ZERO) <= 0 && !hasPayments) {
            return;
        }

        html.append("<section class='payment-summary'>")
                .append("<div class='section-title'>")
                .append(saleReceipt ? "Payment receipt" : "Payments applied")
                .append("</div>")
                .append("<table class='payment-grid'><tr>")
                .append("<td><span>Payment status</span><strong>")
                .append(escapeHtml(nullToEmpty(receipt.getStatus())))
                .append("</strong></td>")
                .append("<td><span>Payment date</span><strong>")
                .append(escapeHtml(invoiceDate))
                .append("</strong></td>")
                .append("<td><span>Total paid</span><strong>")
                .append(symbol).append(formatMoney(paid, currency))
                .append("</strong></td>")
                .append("</tr></table>");

        if (hasPayments) {
            html.append("<table class='payments-table'><thead><tr>")
                    .append("<th>METHOD</th><th class='num'>AMOUNT</th>")
                    .append("</tr></thead><tbody>");
            for (var payment : receipt.getPayments()) {
                BigDecimal amount = payment.getAmount() == null ? BigDecimal.ZERO : payment.getAmount();
                html.append("<tr><td>")
                        .append(escapeHtml(nullToEmpty(payment.getMethod())))
                        .append("</td><td class='num'>")
                        .append(amount.compareTo(BigDecimal.ZERO) < 0 ? "-" : "")
                        .append(symbol)
                        .append(formatMoney(amount.abs(), currency))
                        .append("</td></tr>");
            }
            html.append("</tbody></table>");
        }

        html.append("</section>");
    }

    private String buildItemName(String nameKm, String nameEn) {
        String km = cleanDisplayText(nameKm).trim();
        String en = cleanDisplayText(nameEn).trim();
        if (!km.isEmpty() && !en.isEmpty() && !km.equalsIgnoreCase(en)) {
            return km + " (" + en + ")";
        }
        return !km.isEmpty() ? km : en;
    }

    private String nullToEmpty(String value) {
        return value == null ? "" : value;
    }

    private String cleanDisplayText(String value) {
        if (value == null) {
            return "";
        }
        return Normalizer.normalize(value, Normalizer.Form.NFC)
                .replace("\u200B", "")
                .replace("\u200C", "")
                .replace("\u200D", "")
                .replace("\uFEFF", "");
    }

    private String formatInvoiceDate(String value) {
        if (value == null || value.isBlank()) {
            return "";
        }
        try {
            java.time.Instant instant = java.time.Instant.parse(value);
            return java.time.format.DateTimeFormatter.ofPattern("dd-MM-yyyy")
                    .withZone(BusinessTime.ZONE)
                    .format(instant);
        } catch (Exception ignored) {
            try {
                return java.time.LocalDateTime.parse(value)
                        .format(java.time.format.DateTimeFormatter.ofPattern("dd-MM-yyyy"));
            } catch (Exception ignoredAgain) {
                return value.length() >= 10 ? value.substring(0, 10) : value;
            }
        }
    }

    private String currencySymbol(String currency) {
        return com.kaknnea.pos.util.MoneyFormatter.symbol(currency);
    }

    private String formatMoney(BigDecimal amount, String currency) {
        return com.kaknnea.pos.util.MoneyFormatter.format(amount, currency);
    }

    /**
     * Appends a small "1 USD = X KHR" + "Total (Riel): Y" note right under
     * the totals — same rate/wording convention the Flutter app's own
     * receipt printing already uses (ReceiptViewModel.showExchangeRate/
     * khrTotal), just rendered as HTML here. A sale's exchangeRateKhr is
     * frozen at creation time (see #create/#createEstimate), so this always
     * shows the rate that was actually in effect when the sale was made,
     * not whatever Settings has now. No-ops for a KHR-denominated sale
     * (nothing to convert) or one made before this field existed (null).
     */
    private void appendExchangeRateLine(StringBuilder html, BigDecimal exchangeRateKhr, String currency, BigDecimal total) {
        if (exchangeRateKhr == null || exchangeRateKhr.compareTo(BigDecimal.ZERO) <= 0) {
            return;
        }
        if (currency != null && "KHR".equalsIgnoreCase(currency)) {
            return;
        }
        BigDecimal safeTotal = total == null ? BigDecimal.ZERO : total;
        BigDecimal khrTotal = safeTotal.multiply(exchangeRateKhr);
        html.append("<div style='width:78mm;margin:3mm 0 0 auto;text-align:right;font-size:10px;line-height:1.5;color:#000;'>")
                .append("Exchange rate: 1 USD = ").append(formatMoney(exchangeRateKhr, "KHR")).append(" KHR<br/>")
                .append("Total (Riel): ").append(formatMoney(khrTotal, "KHR")).append(" ៛")
                .append("</div>");
    }

    /**
     * Bilingual (Khmer/English) counterpart to {@link #appendExchangeRateLine}
     * for the thermal receipt template — same `.row` line style every other
     * total on this template uses, rather than the standard invoice's plain
     * right-aligned block. Same no-op conditions (no rate, or a
     * KHR-denominated sale).
     */
    private void appendThermalExchangeRateLines(StringBuilder html, BigDecimal exchangeRateKhr, String currency, BigDecimal total) {
        if (exchangeRateKhr == null || exchangeRateKhr.compareTo(BigDecimal.ZERO) <= 0) {
            return;
        }
        if (currency != null && "KHR".equalsIgnoreCase(currency)) {
            return;
        }
        BigDecimal safeTotal = total == null ? BigDecimal.ZERO : total;
        BigDecimal khrTotal = safeTotal.multiply(exchangeRateKhr);
        html.append("<div class='row'>")
                .append("  <span>អត្រាប្តូរប្រាក់ / Exchange rate:</span>")
                .append("  <span>1$ = ").append(formatMoney(exchangeRateKhr, "KHR")).append(" ៛</span>")
                .append("</div>")
                .append("<div class='row'>")
                .append("  <span>សរុប (រៀល) / Total (Riel):</span>")
                .append("  <span>").append(formatMoney(khrTotal, "KHR")).append(" ៛</span>")
                .append("</div>");
    }

    private String buildQrImageData(Long saleId, int size) {
        String baseUrl = System.getenv("QR_BASE_URL");
        if (baseUrl == null || baseUrl.isBlank()) {
            baseUrl = "http://localhost:4200";
        }
        if (baseUrl.endsWith("/")) {
            baseUrl = baseUrl.substring(0, baseUrl.length() - 1);
        }
        String data = baseUrl + "/invoice/" + saleId;
        try {
            com.google.zxing.common.BitMatrix matrix = new com.google.zxing.qrcode.QRCodeWriter()
                    .encode(data, com.google.zxing.BarcodeFormat.QR_CODE, size, size);
            java.io.ByteArrayOutputStream out = new java.io.ByteArrayOutputStream();
            com.google.zxing.client.j2se.MatrixToImageWriter.writeToStream(matrix, "PNG", out);
            return "data:image/png;base64," + java.util.Base64.getEncoder().encodeToString(out.toByteArray());
        } catch (Exception e) {
            return null;
        }
    }

}
