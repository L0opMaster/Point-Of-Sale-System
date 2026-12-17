package com.kaknnea.pos.service;

import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.kaknnea.pos.domain.BusinessSettings;
import com.kaknnea.pos.domain.Shift;
import com.kaknnea.pos.domain.ShiftZReport;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.dto.XReportDtos;
import com.kaknnea.pos.dto.ZReportDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.BusinessSettingsRepository;
import com.kaknnea.pos.repository.ShiftRepository;
import com.kaknnea.pos.repository.ShiftZReportRepository;
import com.kaknnea.pos.repository.UserRepository;
import com.kaknnea.pos.security.StoreAccessService;
import com.kaknnea.pos.util.BusinessTime;
import com.kaknnea.pos.util.SecurityUtil;
import jakarta.persistence.EntityManager;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.context.annotation.Lazy;
import org.springframework.security.access.AccessDeniedException;
import org.springframework.data.domain.PageRequest;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Propagation;
import org.springframework.transaction.annotation.Transactional;

import java.math.BigDecimal;
import java.time.Instant;
import java.util.List;

/**
 * The Z Report: created once, in the SAME transaction that makes a shift CLOSED, and only ever read afterwards.
 *
 * <p>{@link #finalizeShift} is called by {@code ShiftService} from the two places a shift becomes CLOSED - a close
 * (cashier, manager, or manager force-close) and a manager's approval of a pending count - right after the status
 * changes and inside the transaction that already holds the shift row lock. It cannot run on its own
 * (propagation MANDATORY), so "shift CLOSED" and "Z Report exists" commit or roll back together.
 *
 * <p>The report is a frozen copy: the money sections are the X Report's own calculation (ledger for the drawer,
 * Payment.shift for payments, Sale.shift for sales) evaluated once, the names and currency are copied as they are
 * at that moment, and nothing is looked up again when the report is read.
 */
@Service
public class ZReportService {

    private static final Logger log = LoggerFactory.getLogger(ZReportService.class);

    /** Bump when the shape of the stored snapshot changes; old rows keep the version they were written with. */
    public static final int SCHEMA_VERSION = 1;

    /** What the finalizing code knows that the Shift row alone does not. */
    public record Finalization(
            String closePath,
            User forceClosedBy,
            User forceAuthorisedBy,
            String forceReason,
            BigDecimal varianceThreshold,
            long heldTickets,
            long inProgressTickets,
            BigDecimal outstandingCredit) {}

    private final ShiftZReportRepository zReportRepository;
    private final ShiftRepository shiftRepository;
    private final UserRepository userRepository;
    private final BusinessSettingsRepository businessSettingsRepository;
    private final XReportService xReportService;
    private final ObjectMapper objectMapper;
    private final EntityManager entityManager;
    private final SettingsResolver settingsResolver;
    private final StoreAccessService storeAccess;
    private final StoreScopeGuard storeScope;
    private final DocumentNumberService documentNumbers;

    public ZReportService(ShiftZReportRepository zReportRepository, ShiftRepository shiftRepository,
            UserRepository userRepository, BusinessSettingsRepository businessSettingsRepository,
            @Lazy XReportService xReportService, ObjectMapper objectMapper, EntityManager entityManager,
            SettingsResolver settingsResolver, StoreAccessService storeAccess, StoreScopeGuard storeScope, DocumentNumberService documentNumbers) {
        this.zReportRepository = zReportRepository;
        this.shiftRepository = shiftRepository;
        this.userRepository = userRepository;
        this.businessSettingsRepository = businessSettingsRepository;
        this.xReportService = xReportService;
        this.objectMapper = objectMapper;
        this.entityManager = entityManager;
        this.settingsResolver = settingsResolver;
        this.storeAccess = storeAccess;
        this.storeScope = storeScope;
        this.documentNumbers = documentNumbers;
    }

    /** The store of a shift: its own, else its register's; null when neither is known. */
    static Long storeIdOf(Shift shift) {
        if (shift.getStore() != null) {
            return shift.getStore().getId();
        }
        return shift.getRegister() != null && shift.getRegister().getStore() != null ? shift.getRegister().getStore().getId() : null;
    }

    /**
     * Writes the shift's Z Report. Must run inside the transaction that sets the shift CLOSED (and holds its lock).
     *
     * @throws IllegalStateException if the shift is not CLOSED or already has a Z Report - a bug, never a user error;
     *         the exception rolls the whole finalization back
     */
    @Transactional(propagation = Propagation.MANDATORY)
    public ShiftZReport finalizeShift(Shift shift, Finalization f) {
        if (!"CLOSED".equals(shift.getStatus())) {
            throw new IllegalStateException("Shift #" + shift.getId() + " is " + shift.getStatus()
                    + ": only a CLOSED shift gets a Z Report");
        }
        if (zReportRepository.existsByShiftId(shift.getId())) {
            throw new IllegalStateException("Shift #" + shift.getId() + " already has a Z Report");
        }
        Instant finalizedAt = Instant.now();
        ZReportDtos.ZReportSnapshot snapshot;
        String pending = shift.getPendingZFigures();
        if (pending != null) {
            // Approval of a pending count: the figures are the ones frozen at the cashier's count (T2). Nothing is
            // recalculated from live sales / payments / open items - activity in other shifts since then is not
            // part of this shift's final report.
            snapshot = fromJson(pending, shift.getId());
            requireSameCount(snapshot, shift);
        } else {
            // A direct close (count and close are one moment), or a shift that went pending before count
            // snapshots existed: only the figures of right now are available, and the report says so.
            String basis = "APPROVED_AFTER_PENDING".equals(f.closePath()) ? "APPROVAL_FALLBACK" : "CLOSE";
            snapshot = freeze(shift, f.varianceThreshold(), f.heldTickets(), f.inProgressTickets(),
                    f.outstandingCredit(), finalizedAt, basis);
        }
        applyFinalization(snapshot, shift, f, finalizedAt);
        String number = nextReportNumber(finalizedAt, storeIdOf(shift));
        if (snapshot.getStoreHeader() == null) {
            snapshot.setStoreHeader(storeHeader(storeIdOf(shift)));
        }
        snapshot.setReportNumber(number);
        ShiftZReport saved = zReportRepository.save(new ShiftZReport(shift, number, SCHEMA_VERSION, finalizedAt, toJson(snapshot)));
        // Surface a unique-constraint violation here, inside the finalizing transaction, so it rolls everything back.
        entityManager.flush();
        // The cashier's frozen count has been consumed by the final report.
        shift.setPendingZFigures(null);
        return saved;
    }

    /**
     * Freezes the figures of a shift that has just been counted and is going to PENDING_APPROVAL (T2). The returned
     * JSON is stored on the shift in the same transaction that sets the status, so the shift is never pending without
     * it. Contains no approval data - that belongs to the approval event and is added by {@link #finalizeShift}.
     */
    @Transactional(propagation = Propagation.MANDATORY)
    public String capturePending(Shift shift, BigDecimal varianceThreshold, long heldTickets, long inProgressTickets,
            BigDecimal outstandingCredit) {
        if (!"PENDING_APPROVAL".equals(shift.getStatus())) {
            throw new IllegalStateException("Shift #" + shift.getId() + " is " + shift.getStatus()
                    + ": a pending Z snapshot is only taken for PENDING_APPROVAL");
        }
        return toJson(freeze(shift, varianceThreshold, heldTickets, inProgressTickets, outstandingCredit,
                Instant.now(), "CASHIER_COUNT"));
    }

    /** The count stored on the shift must be the count the snapshot was taken at: anything else is a defect. */
    private void requireSameCount(ZReportDtos.ZReportSnapshot z, Shift shift) {
        ZReportDtos.ZShift s = z.getShift();
        if (!sameAmount(s.getClosingCash(), shift.getClosingCash()) || !sameAmount(s.getExpectedCash(), shift.getExpectedCash())
                || !sameAmount(s.getVariance(), shift.getVariance())) {
            throw new IllegalStateException("The pending Z snapshot of shift #" + shift.getId()
                    + " does not match the shift's stored count - refusing to finalize");
        }
    }

    private static boolean sameAmount(BigDecimal a, BigDecimal b) {
        return a == null ? b == null : b != null && a.compareTo(b) == 0;
    }

    /** The finalization event itself (T3): closing time, approval and force-close details. */
    private void applyFinalization(ZReportDtos.ZReportSnapshot z, Shift shift, Finalization f, Instant finalizedAt) {
        z.setFinalizedAt(finalizedAt);
        z.getShift().setStatus(shift.getStatus());
        z.getShift().setClosedAt(shift.getClosedAt());

        ZReportDtos.ZApproval a = new ZReportDtos.ZApproval();
        a.setClosePath(f.closePath());
        a.setVarianceThreshold(f.varianceThreshold());
        a.setVarianceOverThreshold(shift.getVariance() != null && f.varianceThreshold() != null
                && shift.getVariance().abs().compareTo(f.varianceThreshold()) > 0);
        if (shift.getApprovedBy() != null) {
            a.setApprovedById(shift.getApprovedBy().getId());
            a.setApprovedBy(shift.getApprovedBy().getFullName());
        }
        a.setApprovedAt(shift.getApprovedAt());
        a.setApprovalNote(shift.getApprovalNote());
        z.setApproval(a);

        if (f.forceClosedBy() != null) {
            ZReportDtos.ZForceClose fc = new ZReportDtos.ZForceClose();
            fc.setForceClosedById(f.forceClosedBy().getId());
            fc.setForceClosedBy(f.forceClosedBy().getFullName());
            if (f.forceAuthorisedBy() != null) {
                fc.setAuthorisedById(f.forceAuthorisedBy().getId());
                fc.setAuthorisedBy(f.forceAuthorisedBy().getFullName());
            }
            fc.setReason(f.forceReason());
            z.setForceClose(fc);
        }
    }

    /**
     * The shift's report figures as of {@code countedAt}: identity and display names, the money sections (the X
     * Report's own calculation), what was still open, the stored count and the currency. No approval, no force-close,
     * no report number, no finalized time - those belong to the finalization event.
     */
    private ZReportDtos.ZReportSnapshot freeze(Shift shift, BigDecimal varianceThreshold, long heldTickets,
            long inProgressTickets, BigDecimal outstandingCredit, Instant countedAt, String basis) {
        // The money sections: the X Report's own figures for this shift, evaluated now, once.
        XReportDtos.XReportResponse figures = xReportService.snapshotFigures(shift);

        ZReportDtos.ZReportSnapshot z = new ZReportDtos.ZReportSnapshot();
        z.setSchemaVersion(SCHEMA_VERSION);
        z.setFiguresBasis(basis);
        z.setStoreHeader(storeHeader(storeIdOf(shift)));
        z.setCurrency(businessSettingsRepository.findFirstByOrderByIdAsc().map(BusinessSettings::getCurrency).orElse(null));

        ZReportDtos.ZShift s = new ZReportDtos.ZShift();
        s.setShiftId(shift.getId());
        s.setStatus(shift.getStatus());
        if (shift.getStore() != null) {
            s.setStoreId(shift.getStore().getId());
            s.setStoreName(shift.getStore().getName());
        }
        if (shift.getRegister() != null) {
            s.setRegisterId(shift.getRegister().getId());
            s.setRegisterCode(shift.getRegister().getCode());
            s.setRegisterName(shift.getRegister().getName());
        }
        if (shift.getOpenedBy() != null) {
            s.setOpenedById(shift.getOpenedBy().getId());
            s.setOpenedBy(shift.getOpenedBy().getFullName());
        }
        s.setOpenedAt(shift.getOpenedAt());
        s.setCountedAt(countedAt);
        if (shift.getClosedBy() != null) {
            s.setClosedById(shift.getClosedBy().getId());
            s.setClosedBy(shift.getClosedBy().getFullName());
        }
        s.setClosedAt(shift.getClosedAt());
        // The shift is the source of truth for these four (set at the count).
        s.setOpeningCash(shift.getOpeningCash());
        s.setClosingCash(shift.getClosingCash());
        s.setExpectedCash(shift.getExpectedCash());
        s.setVariance(shift.getVariance());
        z.setShift(s);

        ZReportDtos.ZOpenItems open = new ZReportDtos.ZOpenItems();
        open.setHeldTickets(heldTickets);
        open.setInProgressTickets(inProgressTickets);
        open.setOutstandingCredit(outstandingCredit == null ? BigDecimal.ZERO : outstandingCredit);
        z.setOpenItemsAtClose(open);

        z.setSales(figures.getSales());
        z.setPayments(figures.getPayments());
        z.setRefunds(figures.getRefunds());
        z.setRepayments(figures.getRepayments());
        z.setCashDrawer(figures.getCashDrawer());
        boolean reconciled = shift.getExpectedCash() != null && figures.getCashDrawer().getExpectedCash() != null
                && shift.getExpectedCash().compareTo(figures.getCashDrawer().getExpectedCash()) == 0;
        z.setCashReconciled(reconciled);
        if (!reconciled) {
            // Not expected: the ledger is frozen from the count on. Recorded, not hidden - and not a reason to stop a close.
            log.warn("Z figures for shift #{}: ledger expected cash {} differs from the shift's stored expected cash {}",
                    shift.getId(), figures.getCashDrawer().getExpectedCash(), shift.getExpectedCash());
        }
        return z;
    }

    private ZReportDtos.ZStoreHeader storeHeader(Long storeId) {
        SettingsResolver.ReceiptHeader h = settingsResolver.receiptHeader(storeId);
        ZReportDtos.ZStoreHeader header = new ZReportDtos.ZStoreHeader();
        header.setBusinessName(h.businessName());
        header.setAddress(h.address());
        header.setPhone(h.phone());
        header.setTaxIdLine(h.taxIdLine());
        header.setFooter(h.footer());
        return header;
    }

    /**
     * The report number, gapless per counter and year (decision 36). The store that owns today's counter - the only store of a one-store
     * shop, or the store that has produced Z Reports (V181 picks it; with none yet, the first to close a shift claims it) - keeps
     * {@code Z-YYYY-NNNNNN}. Any other store numbers {@code <its invoice prefix>Z-YYYY-NNNNNN} from its own counter (per store and year), or
     * {@code S<id>-Z-...} when it has no prefix. The counter row is upserted inside this transaction, so it stays locked until commit
     * (concurrent finalizations queue behind it) and a rollback returns the number.
     */
    private String nextReportNumber(Instant finalizedAt, Long storeId) {
        int year = finalizedAt.atZone(BusinessTime.ZONE).getYear();
        if (storeId == null || storeAccess.onlyStoreId() != null || ownsLegacyCounter(storeId)) {
            entityManager.createNativeQuery("INSERT INTO z_report_counters (report_year, last_number) VALUES (:y, 1)"
                            + " ON DUPLICATE KEY UPDATE last_number = last_number + 1")
                    .setParameter("y", year).executeUpdate();
            Number next = (Number) entityManager
                    .createNativeQuery("SELECT last_number FROM z_report_counters WHERE report_year = :y FOR UPDATE")
                    .setParameter("y", year).getSingleResult();
            return String.format("Z-%d-%06d", year, next.longValue());
        }
        entityManager.createNativeQuery("INSERT INTO z_report_store_counters (store_id, report_year, last_number) VALUES (:s, :y, 1)"
                        + " ON DUPLICATE KEY UPDATE last_number = last_number + 1")
                .setParameter("s", storeId).setParameter("y", year).executeUpdate();
        Number next = (Number) entityManager
                .createNativeQuery("SELECT last_number FROM z_report_store_counters WHERE store_id = :s AND report_year = :y FOR UPDATE")
                .setParameter("s", storeId).setParameter("y", year).getSingleResult();
        String prefix = documentNumbers.prefixOf(storeId);
        if (prefix == null) {
            prefix = "S" + storeId + "-";
        } else if (!prefix.matches(".*[-_./]$")) {
            prefix = prefix + "-";
        }
        return String.format("%sZ-%d-%06d", prefix, year, next.longValue());
    }

    /** True when {@code storeId} is the store that keeps today's counter; the first caller with no owner yet becomes it. */
    private boolean ownsLegacyCounter(Long storeId) {
        entityManager.createNativeQuery("INSERT IGNORE INTO z_report_legacy_owner (id, store_id) VALUES (1, :s)").setParameter("s", storeId).executeUpdate();
        Number owner = (Number) entityManager.createNativeQuery("SELECT store_id FROM z_report_legacy_owner WHERE id = 1").getSingleResult();
        return owner.longValue() == storeId;
    }

    private ZReportDtos.ZReportSnapshot fromJson(String json, Long shiftId) {
        try {
            return objectMapper.readValue(json, ZReportDtos.ZReportSnapshot.class);
        } catch (JsonProcessingException e) {
            throw new IllegalStateException("The stored Z figures of shift #" + shiftId + " cannot be read", e);
        }
    }

    private String toJson(ZReportDtos.ZReportSnapshot snapshot) {
        try {
            return objectMapper.writeValueAsString(snapshot);
        } catch (JsonProcessingException e) {
            throw new IllegalStateException("Could not serialize the Z Report snapshot", e);
        }
    }

    /**
     * The finalized Z Report of a shift, exactly as stored. Nothing is recalculated and nothing is created here: a
     * shift without a finalized Z Report gets a business error, never a freshly generated one.
     *
     * <p>Same access rule as the X Report of a named shift: the shift's own cashier, someone who may manage any
     * shift, or a SHIFTS_REPORTS_VIEW_ALL holder.
     */
    @Transactional(readOnly = true)
    public ZReportDtos.ZReportSnapshot read(Long shiftId) {
        User actor = userRepository.findByEmail(SecurityUtil.currentUsername()).orElseThrow();
        // A device bound to one register that names another register in the header is refused, as everywhere else.
        ShiftResolver.effectiveRegisterId();
        Shift shift = shiftRepository.findById(shiftId).orElseThrow(() -> new ApiException("Shift not found"));
        boolean own = shift.getOpenedBy() != null && shift.getOpenedBy().getId().equals(actor.getId());
        if (!own && !ShiftResolver.mayViewAnyShiftReport()) {
            throw new AccessDeniedException("Not allowed to view this shift's report");
        }
        // a store the caller may not use: AUDIT logs and allows, ENFORCE refuses (an all-stores user may read any)
        Long storeId = storeIdOf(shift);
        if (storeId != null) {
            storeScope.authorize(storeId, "Z Report of shift " + shiftId);
        }
        ShiftZReport stored = zReportRepository.findByShiftId(shiftId).orElseThrow(() -> new ApiException(
                "Shift #" + shiftId + " has no finalized Z Report" + ("CLOSED".equals(shift.getStatus())
                        ? " (it was closed before Z Reports existed)" : " (it is not closed yet)")));
        try {
            return objectMapper.readValue(stored.getSnapshotJson(), ZReportDtos.ZReportSnapshot.class);
        } catch (JsonProcessingException e) {
            throw new IllegalStateException("The stored Z Report of shift #" + shiftId + " cannot be read", e);
        }
    }

    /** Newest-first cap on the list; a shift's Z Report is still reachable by id beyond it. */
    public static final int LIST_MAX = 500;

    /**
     * The finalized shifts whose Z Report the caller may open - the same rule {@link #read} applies, so the list never
     * offers a report that opening would refuse: the caller's own shifts, or every shift for someone who may manage
     * any shift or holds SHIFTS_REPORTS_VIEW_ALL. Only shifts that HAVE a stored Z Report are listed (an open or pending shift,
     * or one closed before Z Reports existed, has none); nothing is generated here.
     */
    @Transactional(readOnly = true)
    public List<ZReportDtos.ZReportListItem> listAvailable(int limit) {
        return listAvailable(limit, null);
    }

    /** {@link #listAvailable(int)} for one store ({@code storeFilter}) or, with none, the caller's stores (everything for an all-stores caller). */
    @Transactional(readOnly = true)
    public List<ZReportDtos.ZReportListItem> listAvailable(int limit, Long storeFilter) {
        StoreScopeGuard.QueryScope scope = storeScope.queryScope(storeScope.listScope(storeFilter, "Z Report list"));
        User actor = userRepository.findByEmail(SecurityUtil.currentUsername()).orElseThrow();
        ShiftResolver.effectiveRegisterId();
        PageRequest page = PageRequest.of(0, Math.max(1, Math.min(limit, LIST_MAX)));
        List<ShiftZReportRepository.ListRow> rows = ShiftResolver.mayViewAnyShiftReport()
                ? zReportRepository.findAllListed(scope.restrict(), scope.storeIds(), scope.includeUnassigned(), page)
                : zReportRepository.findListedByOpenedBy(actor.getId(), scope.restrict(), scope.storeIds(), scope.includeUnassigned(), page);
        return rows.stream().map(r -> {
            ZReportDtos.ZReportListItem item = new ZReportDtos.ZReportListItem();
            item.setShiftId(r.getShiftId());
            item.setReportNumber(r.getReportNumber());
            item.setFinalizedAt(r.getFinalizedAt());
            item.setStoreName(r.getStoreName());
            item.setRegisterCode(r.getRegisterCode());
            item.setRegisterName(r.getRegisterName());
            item.setOpenedById(r.getOpenedById());
            item.setOpenedBy(r.getOpenedByName());
            item.setOpenedAt(r.getOpenedAt());
            item.setClosedAt(r.getClosedAt());
            item.setClosingCash(r.getClosingCash());
            item.setVariance(r.getVariance());
            return item;
        }).toList();
    }
}
