package com.kaknnea.pos.repository;

import com.kaknnea.pos.domain.Sale;
import java.util.List;
import java.util.Optional;
import java.math.BigDecimal;
import java.time.Instant;
import java.time.LocalDate;
import java.util.Collection;
import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;
import jakarta.persistence.LockModeType;

public interface SaleRepository extends JpaRepository<Sale, Long> {
  interface ReservedProductQuantityView {
    Long getProductId();
    BigDecimal getReservedQty();
  }

  List<Sale> findByCustomerId(Long customerId);

  /** One page of a customer's sales; the caller supplies the sort (see CustomerService#history). */
  org.springframework.data.domain.Slice<Sale> findByCustomerId(Long customerId, Pageable pageable);

  /** Every Sale a "Pay Bill"/credit settlement stamped with this billNumber (see Sale.billNumber's doc comment) — used to rebuild the combined bill view after the fact, since billNumber itself carries no relationship, just a shared string. */
  List<Sale> findByBillNumberOrderByIdAsc(String billNumber);

  /** Every Sale a combined multi-table "Pay Bill" stamped with this combinedBillNumber (see Sale.combinedBillNumber's doc comment) — used to rebuild the combined bill view, grouped back out by table, after the fact. */
  List<Sale> findByCombinedBillNumberOrderByIdAsc(String combinedBillNumber);

  boolean existsByLinesProductId(Long productId);

  /**
   * How many delivery-note lines (of ANY note, cancelled ones included) point at one of these sale lines. A delivery-note
   * line keeps a foreign key to its sale line for as long as the row exists, whatever the note's status, so a sale line
   * that is counted here can neither be deleted nor replaced; it is also evidence that stock may have moved for it.
   * Callers pass a non-empty collection.
   */
  @Query("select count(l) from DeliveryNoteLine l where l.saleLine.id in :saleLineIds")
  long countDeliveryNoteLinesForSaleLines(@Param("saleLineIds") Collection<Long> saleLineIds);

  @Lock(LockModeType.PESSIMISTIC_WRITE)
  @Query("select s from Sale s where s.id = :id")
  Optional<Sale> findByIdForUpdate(@Param("id") Long id);

  /**
   * Candidate IDs for the stale-IN_PROGRESS-ticket sweep — see
   * HeldTicketService#autoReleaseIfStillStale. Deliberately unlocked (no
   * {@code @Lock} here, unlike {@link #findByIdForUpdate}) and returns bare
   * IDs, not entities: this is just a snapshot to iterate over, and every
   * candidate gets re-verified fresh under its own row lock before anything
   * is actually changed, since this list can already be stale itself by
   * the time the sweep gets to it.
   */
  @Query("select s.id from Sale s where s.status = 'IN_PROGRESS' and s.lastActivityAt < :cutoff")
  List<Long> findStaleInProgressTicketIds(@Param("cutoff") Instant cutoff);

  @Query("SELECT s FROM Sale s WHERE s.customer.id = :customerId AND s.status = :status ORDER BY s.creditDueAt ASC NULLS LAST, s.createdAt ASC")
  List<Sale> findByCustomerIdAndStatusOrderByCreditDueAtAscCreatedAtAsc(@Param("customerId") Long customerId,
      @Param("status") String status);

  Optional<Sale> findByClientRef(String clientRef);

  List<Sale> findByStatusOrderByCreatedAtDesc(String status);

  List<Sale> findByShiftIdAndStatus(Long shiftId, String status);

  List<Sale> findByShiftIdAndStatusOrderByCreatedAtDesc(Long shiftId, String status);

  List<Sale> findByShiftIdOrderByCreatedAtDesc(Long shiftId);

  /**
   * One page of {@link #findByShiftIdAndStatusOrderByCreatedAtDesc} /
   * {@link #findByShiftIdOrderByCreatedAtDesc} — same filter and order,
   * sliced. A {@code Slice} rather than a {@code Page}: the receipts screen
   * never needs the total, so this skips the extra COUNT query on every
   * scroll.
   */
  org.springframework.data.domain.Slice<Sale> findByShiftIdAndStatus(Long shiftId, String status, Pageable pageable);

  org.springframework.data.domain.Slice<Sale> findByShiftId(Long shiftId, Pageable pageable);

  @Query("select count(s.id) from Sale s where s.shift.id = :shiftId and s.status = 'HOLD'")
  long countHeldTicketsByShift(@Param("shiftId") Long shiftId);

  @Query("select count(s.id) from Sale s where s.shift.id = :shiftId and s.status in ('DRAFT','IN_PROGRESS')")
  long countInProgressTicketsByShift(@Param("shiftId") Long shiftId);

  @Query("""
      select s from Sale s
      left join fetch s.customer
      where s.shift.id = :shiftId
        and s.status in ('DRAFT','IN_PROGRESS')
      order by s.createdAt desc, s.id desc
      """)
  List<Sale> findInProgressTicketsByShift(@Param("shiftId") Long shiftId);

  @Query("""
      select s from Sale s
      left join fetch s.customer
      where s.shift.id = :shiftId
        and s.status = 'HOLD'
      order by s.createdAt desc, s.id desc
      """)
  List<Sale> findHeldTicketsByShift(@Param("shiftId") Long shiftId);

  @Query("select coalesce(sum(s.grandTotal - s.paidAmount), 0) from Sale s where s.shift.id = :shiftId and s.status = 'CREDIT'")
  BigDecimal outstandingCreditByShift(@Param("shiftId") Long shiftId);

  List<Sale> findAllByOrderByCreatedAtDesc();

  @Query("select s from Sale s where s.status like 'ESTIMATE%' order by s.createdAt desc")
  List<Sale> findEstimates();

  @Query("select s from Sale s where s.status like 'ESTIMATE%' and s.status = :status order by s.createdAt desc")
  List<Sale> findEstimatesByStatus(@Param("status") String status);

  long countByStatusIn(Collection<String> statuses);

  @Query("""
      select s from Sale s
      left join fetch s.customer
      where upper(s.status) = 'CREDIT'
        and coalesce(s.grandTotal, 0) > coalesce(s.paidAmount, 0)
      order by s.creditDueAt asc nulls last, s.createdAt asc, s.id asc
      """)
  List<Sale> findOpenReceivables(Pageable pageable);

  /** Voided sales (count, total) of the given shifts. */
  @Query("select count(s), coalesce(sum(s.grandTotal), 0) from Sale s where s.shift.id in :shiftIds and s.status = 'VOID'")
  List<Object[]> countVoidsInShifts(@Param("shiftIds") Collection<Long> shiftIds);

  /**
   * Open credit sales per store, summed in the database: (store id or null, count, credit sales total, collected, outstanding). A sale's
   * store is its own, else its table's, else its shift's, else that shift's register's (the order {@code SaleStores} uses).
   */
  @Query("""
      select coalesce(s.store.id, tb.store.id, sh.store.id, shr.store.id), count(s), coalesce(sum(s.grandTotal), 0), coalesce(sum(s.paidAmount), 0),
             coalesce(sum(s.grandTotal - s.paidAmount), 0)
      from Sale s left join s.table tb left join s.shift sh left join sh.register shr
      where upper(s.status) = 'CREDIT' and coalesce(s.grandTotal, 0) > coalesce(s.paidAmount, 0)
      group by coalesce(s.store.id, tb.store.id, sh.store.id, shr.store.id)
      """)
  List<Object[]> summarizeOpenReceivablesByStore();

  /** {@link #findOpenReceivables} for the credit sales of one store (same store rule as above). */
  @Query("""
      select s from Sale s
      left join fetch s.customer
      left join s.table tb left join s.shift sh left join sh.register shr
      where upper(s.status) = 'CREDIT'
        and coalesce(s.grandTotal, 0) > coalesce(s.paidAmount, 0)
        and coalesce(s.store.id, tb.store.id, sh.store.id, shr.store.id) = :storeId
      order by s.creditDueAt asc nulls last, s.createdAt asc, s.id asc
      """)
  List<Sale> findOpenReceivablesInStore(@Param("storeId") Long storeId, Pageable pageable);

  @Query("""
      select count(s) from Sale s
      where upper(s.status) = 'CREDIT'
        and coalesce(s.grandTotal, 0) > coalesce(s.paidAmount, 0)
      """)
  long countOpenReceivables();

  @Query("""
      select coalesce(sum(coalesce(s.grandTotal, 0) - coalesce(s.paidAmount, 0)), 0)
      from Sale s
      where upper(s.status) = 'CREDIT'
        and coalesce(s.grandTotal, 0) > coalesce(s.paidAmount, 0)
      """)
  BigDecimal sumOpenReceivableOutstanding();

  @Query("""
      select coalesce(sum(coalesce(s.grandTotal, 0) - coalesce(s.paidAmount, 0)), 0)
      from Sale s
      where upper(s.status) = 'CREDIT'
        and coalesce(s.grandTotal, 0) > coalesce(s.paidAmount, 0)
        and s.createdAt < :cutoff
      """)
  BigDecimal sumOpenReceivableOutstandingBefore(@Param("cutoff") Instant cutoff);

  @Query("""
      select distinct s from Sale s
      left join fetch s.customer
      left join fetch s.payments
      where upper(s.status) = 'CREDIT'
        and coalesce(s.grandTotal, 0) > coalesce(s.paidAmount, 0)
      order by s.createdAt asc, s.id asc
      """)
  List<Sale> findOutstandingReportSales();

  @Query("""
      select s from Sale s
      where (:shiftId is null or s.shift.id = :shiftId)
        and (:status is null or s.status = :status)
        and (:dateFrom is null or s.createdAt >= :dateFrom)
        and (:dateTo is null or s.createdAt < :dateTo)
      order by s.createdAt desc
      """)
  List<Sale> findFiltered(
      @Param("shiftId") Long shiftId,
      @Param("status") String status,
      @Param("dateFrom") Instant dateFrom,
      @Param("dateTo") Instant dateTo);

  @Query("""
      select s from Sale s
      where s.createdAt >= :dateFrom
        and s.createdAt < :dateTo
        and s.status in :statuses
      order by s.createdAt asc, s.id asc
      """)
  List<Sale> findReportSalesByCreatedAt(
      @Param("dateFrom") Instant dateFrom,
      @Param("dateTo") Instant dateTo,
      @Param("statuses") Collection<String> statuses);

  @Query("""
      select s from Sale s
      where s.status in :statuses
        and (
          (s.orderDate is not null and s.orderDate >= :fromDate and s.orderDate <= :toDate)
          or (s.orderDate is null and s.createdAt >= :createdFrom and s.createdAt < :createdTo)
        )
      order by s.createdAt asc, s.id asc
      """)
  List<Sale> findReportSalesByInvoiceDate(
      @Param("fromDate") LocalDate fromDate,
      @Param("toDate") LocalDate toDate,
      @Param("createdFrom") Instant createdFrom,
      @Param("createdTo") Instant createdTo,
      @Param("statuses") Collection<String> statuses);

  @Query("select sum(s.totalAmount) as total, count(s.id) as count from Sale s where s.shift.id = :shiftId and s.status in ('PAID','CREDIT')")
  ShiftSalesView salesByShift(@Param("shiftId") Long shiftId);

  /**
   * X Report sales activity of a shift (Sale.shift = where the order was created), one row per status:
   * status, count, subtotal, discountAmount, taxAmount, grandTotal, creditReturnAmount.
   */
  @Query("""
      select s.status, count(s), coalesce(sum(s.subtotal), 0), coalesce(sum(s.discountAmount), 0),
             coalesce(sum(s.taxAmount), 0), coalesce(sum(s.grandTotal), 0), coalesce(sum(s.creditReturnAmount), 0)
      from Sale s where s.shift.id = :shiftId and s.status in :statuses group by s.status
      """)
  List<Object[]> xReportSalesByStatus(@Param("shiftId") Long shiftId, @Param("statuses") Collection<String> statuses);

  @Query("select coalesce(sum(s.grandTotal), 0) from Sale s where s.customer.id = :customerId and s.status not in ('VOID')")
  BigDecimal totalSalesByCustomerId(@Param("customerId") Long customerId);

  @Query("select max(s.createdAt) from Sale s where s.customer.id = :customerId and s.status not in ('VOID')")
  Instant latestPurchaseDateByCustomerId(@Param("customerId") Long customerId);

  boolean existsByCustomerIdAndStatusAndCreditDueAtBefore(Long customerId, String status, Instant creditDueAt);

  @Query("""
      select s from Sale s
      where (:shiftId is null or s.shift.id = :shiftId)
        and s.status in ('HOLD','IN_PROGRESS','DRAFT')
      order by s.createdAt desc
      """)
  List<Sale> findOpenTickets(@Param("shiftId") Long shiftId);

  /**
   * Same REJECTED exclusion as {@link #findReservedQuantitiesByProductIds}'s
   * doc comment explains: {@code Sale.acceptanceStatus} turning REJECTED
   * never changes {@code status} away from HOLD (see {@code
   * SaleService#reject}), so without this filter a rejected order would
   * claim its predefined-ticket slot forever — never releasable once its
   * dining session/bill has otherwise been settled.
   */
  @Query("""
      select count(s) from Sale s
      where s.predefinedTicket.id = :predefinedTicketId
        and s.status in ('HOLD','IN_PROGRESS','DRAFT')
        and (s.acceptanceStatus is null or s.acceptanceStatus <> 'REJECTED')
      """)
  long countActiveByPredefinedTicketId(@Param("predefinedTicketId") Long predefinedTicketId);

  /** See {@link #countActiveByPredefinedTicketId}'s doc comment. */
  @Query("""
      select count(s) from Sale s
      where s.predefinedTicket.id = :predefinedTicketId
        and (:excludeSaleId is null or s.id <> :excludeSaleId)
        and s.status in ('HOLD','IN_PROGRESS','DRAFT')
        and (s.acceptanceStatus is null or s.acceptanceStatus <> 'REJECTED')
      """)
  long countActiveByPredefinedTicketIdExcluding(@Param("predefinedTicketId") Long predefinedTicketId,
      @Param("excludeSaleId") Long excludeSaleId);

  /**
   * Same REJECTED exclusion as {@link #countActiveByPredefinedTicketId}'s
   * doc comment explains, for table occupancy instead of a predefined-ticket
   * slot. Feeds {@code HeldTicketService#assertTableAvailable}/{@code
   * #freeTableIfUnused} and {@code DiningSessionService
   * #freeTableIfNoOtherOpenSession} — without this filter, a rejected
   * order left at status HOLD (see {@code SaleService#reject}) keeps a
   * table stuck OCCUPIED/"IN USE" forever, even after every other order on
   * it has been paid and its dining session closed, since nothing else
   * ever changes that rejected Sale's status away from HOLD.
   *
   * <p>DRAFT is deliberately NOT counted: it only exists for the moment
   * between tapping Charge and finishing payment, so an abandoned one (app
   * closed, payment cancelled) must never lock the table. See
   * {@link #findAbandonedDraftIds}.
   */
  @Query("""
      select count(s) from Sale s
      where s.table.id = :tableId
        and (:excludeSaleId is null or s.id <> :excludeSaleId)
        and s.status in ('HOLD','IN_PROGRESS')
        and (s.acceptanceStatus is null or s.acceptanceStatus <> 'REJECTED')
      """)
  long countActiveByTableIdExcluding(@Param("tableId") Long tableId,
      @Param("excludeSaleId") Long excludeSaleId);

  /** Unpaid DRAFT sales untouched since [cutoff] — candidates for the abandoned-draft sweep. */
  @Query("""
      select s.id from Sale s
      where s.status = 'DRAFT'
        and coalesce(s.paidAmount, 0) = 0
        and coalesce(s.updatedAt, s.createdAt) < :cutoff
      """)
  List<Long> findAbandonedDraftIds(@Param("cutoff") Instant cutoff);

  @Query("""
      select s from Sale s
      where s.status = 'HOLD'
        and s.customer is not null
        and s.paymentTerms is not null
        and s.orderDate is not null
        and s.grandTotal > 0
        and (s.saleNumber is null or s.saleNumber not like 'TICKET-%')
      order by s.createdAt asc
      """)
  List<Sale> findLegacyConfirmedHolds();

  /** Every order (Sale) placed under one dining session, oldest first — the "Order #101/#102/#103" list for a table's session. */
  List<Sale> findByDiningSessionIdOrderByIdAsc(Long diningSessionId);

  /**
   * Every customer/waiter order still awaiting accept/reject, oldest first —
   * the backend-side source of truth {@code GET /api/pos/sales/pending-review-notifications}
   * replays from, so a POS terminal that was closed/disconnected when the
   * live {@code NEW_ORDER} WebSocket event fired still finds out about the
   * order once it (re)opens, instead of it silently sitting unreviewed
   * until someone happens to notice it another way (e.g. the Held Tickets
   * list). See {@link com.kaknnea.pos.service.QrOrderBroadcastService}'s
   * class doc comment for why that live feed has no replay of its own.
   */
  List<Sale> findAllByAcceptanceStatusOrderByCreatedAtAsc(String acceptanceStatus);

  /**
   * Open orders the waiter app shows as "Submitted"/"Accepted": still on hold,
   * past or awaiting staff review, and with NO kitchen ticket yet. An order
   * whose acceptanceStatus stays ACCEPTED after its kitchen ticket exists is
   * excluded here (it shows as that ticket instead) — which is why this asks
   * the database, rather than the app matching sales to a full ticket list.
   */
  @Query("""
      select s from Sale s
      where s.status = 'HOLD'
        and s.acceptanceStatus in ('SUBMITTED', 'ACCEPTED')
        and not exists (select 1 from KitchenTicket kt where kt.sale = s)
      order by s.createdAt asc, s.id asc
      """)
  List<Sale> findAwaitingKitchenTicket();

  /**
   * How much of each product is currently claimed by still-open Sales
   * (held tickets, submitted/accepted QR and waiter orders) rather than
   * actually deducted from stock yet — used both to show a corrected
   * "available to order" figure in the catalog (see
   * {@code ProductService.reservedSaleQtyMap}) and, with an
   * {@code excludeSaleId}, to enforce it: reject placing/editing an order
   * that would claim more than what's actually left once every OTHER open
   * Sale's claim is accounted for (see {@code SaleService
   * .validateStockAvailableConsideringOpenOrders}).
   *
   * <p>{@code left join s.shift sh}, not an inner join: a QR or waiter
   * order (see {@code QrOrderService}/{@code WaiterOrderService}) never
   * gets a shift until it's actually paid — an inner join here would make
   * every still-open QR/waiter order invisible to this query, silently
   * undercounting what's reserved. A shift-less Sale's store can't be
   * determined from its shift, so it uses the store the order itself carries (a QR or waiter order takes its
   * table's store on arrival; a held ticket has its own): an open order reserves stock only in its OWN store.
   * Only an order whose store is truly unknown (no sale store, table store or shift) is counted against whichever
   * store is passed in, as before, rather than excluded just because its store is unknown.
   *
   * <p>Excludes REJECTED orders: {@code Sale.acceptanceStatus} turning
   * REJECTED never changes {@code status} away from HOLD (see
   * {@code DiningSessionService#billableSales}'s identical exclusion for
   * billing), so without this filter a rejected order's claim would never
   * free up.
   */
  @Query("""
      select sl.product.id as productId, coalesce(sum(sl.quantity - coalesce(sl.refundedQuantity, 0)), 0) as reservedQty
      from SaleLine sl
      join sl.sale s
      left join s.shift sh
      left join sh.register shr
      left join s.table tb
      where sl.product.id in :productIds
        and s.stockApplied = false
        and s.status in ('DRAFT', 'HOLD', 'IN_PROGRESS')
        and (s.acceptanceStatus is null or s.acceptanceStatus <> 'REJECTED')
        and (:excludeSaleId is null or s.id <> :excludeSaleId)
        and (:storeId is null
             or coalesce(s.store.id, tb.store.id, sh.store.id, shr.store.id) is null
             or coalesce(s.store.id, tb.store.id, sh.store.id, shr.store.id) = :storeId)
      group by sl.product.id
      """)
  List<ReservedProductQuantityView> findReservedQuantitiesByProductIds(
      @Param("productIds") List<Long> productIds,
      @Param("storeId") Long storeId,
      @Param("excludeSaleId") Long excludeSaleId);

  /**
   * Daily Report sales activity: the sales that became sales (completed_at) in [start, end), one row per shift that
   * owns them (Sale.shift; null shift = unassigned): shiftId, count, subtotal, discountAmount, tax, charges, total,
   * creditSalesCount, creditSales. Every amount is the sale's ORIGINAL frozen value: a credit return lowers grandTotal /
   * taxAmount in place, so the returned part is added back here and shown as its own dated event instead.
   * No join to payments or lines, so a sale can never be counted twice.
   */
  @Query("""
      select s.shift.id, count(s), coalesce(sum(s.subtotal), 0), coalesce(sum(s.discountAmount), 0),
             coalesce(sum(s.taxAmount + s.creditReturnTax), 0),
             coalesce(sum(coalesce(s.deliveryCharge, 0) + coalesce(s.otherCharge, 0)), 0),
             coalesce(sum(s.grandTotal + s.creditReturnAmount), 0),
             coalesce(sum(case when s.creditIssuedAt is not null then 1 else 0 end), 0),
             coalesce(sum(case when s.creditIssuedAt is not null then s.grandTotal + s.creditReturnAmount else 0 end), 0),
             coalesce(sum(case when sh.closedAt is not null and sh.approvedAt is null and s.completedAt > sh.closedAt
                               then 1 else 0 end), 0),
             coalesce(sum(case when sh.closedAt is not null and sh.approvedAt is null and s.completedAt > sh.closedAt
                               then s.grandTotal + s.creditReturnAmount else 0 end), 0)
      from Sale s left join s.shift sh
      where s.completedAt >= :start and s.completedAt < :end and s.status in :statuses
      group by s.shift.id
      """)
  List<Object[]> dailySalesByShift(@Param("start") Instant start, @Param("end") Instant end,
      @Param("statuses") Collection<String> statuses);

  /** Daily Report top products: productId, name en/km, quantity, lineTotal of the sales completed in [start, end). */
  @Query("""
      select p.id, p.nameEn, p.nameKm, coalesce(sum(sl.quantity), 0), coalesce(sum(sl.lineTotal), 0)
      from SaleLine sl join sl.sale s join sl.product p
      where s.completedAt >= :start and s.completedAt < :end and s.status in :statuses
      group by p.id, p.nameEn, p.nameKm
      order by coalesce(sum(sl.lineTotal), 0) desc
      """)
  List<Object[]> dailyTopProducts(@Param("start") Instant start, @Param("end") Instant end,
      @Param("statuses") Collection<String> statuses, Pageable pageable);

  /** Daily Report cashiers (who created the sale): userId, name, count, total of the sales completed in [start, end). */
  @Query("""
      select u.id, u.fullName, count(s), coalesce(sum(s.grandTotal + s.creditReturnAmount), 0)
      from Sale s join s.createdBy u
      where s.completedAt >= :start and s.completedAt < :end and s.status in :statuses
      group by u.id, u.fullName
      order by coalesce(sum(s.grandTotal + s.creditReturnAmount), 0) desc
      """)
  List<Object[]> dailyByCreator(@Param("start") Instant start, @Param("end") Instant end,
      @Param("statuses") Collection<String> statuses);

  /**
   * Daily Report late completion for shifts whose count time is NOT their closed_at (counted and waiting for approval,
   * or approved after a pending count): the completion instant and original total of each sale those shifts own that
   * was completed in [start, end). The caller compares each against the shift's own count time (kept in its snapshot).
   * Only the few such shifts are asked about, so this stays one small query.
   */
  @Query("""
      select s.shift.id, s.completedAt, s.grandTotal + s.creditReturnAmount
      from Sale s
      where s.completedAt >= :start and s.completedAt < :end and s.status in :statuses and s.shift.id in :shiftIds
      """)
  List<Object[]> dailyCompletedForShifts(@Param("start") Instant start, @Param("end") Instant end,
      @Param("statuses") Collection<String> statuses, @Param("shiftIds") Collection<Long> shiftIds);

  /** Daily Report top products when a store / register / shift filter is on: only the sales owned by [shiftIds]. */
  @Query("""
      select p.id, p.nameEn, p.nameKm, coalesce(sum(sl.quantity), 0), coalesce(sum(sl.lineTotal), 0)
      from SaleLine sl join sl.sale s join sl.product p
      where s.completedAt >= :start and s.completedAt < :end and s.status in :statuses and s.shift.id in :shiftIds
      group by p.id, p.nameEn, p.nameKm
      order by coalesce(sum(sl.lineTotal), 0) desc
      """)
  List<Object[]> dailyTopProductsForShifts(@Param("start") Instant start, @Param("end") Instant end,
      @Param("statuses") Collection<String> statuses, @Param("shiftIds") Collection<Long> shiftIds, Pageable pageable);

  /** Daily Report cashiers (who created the sale) when a scope filter is on: only the sales owned by [shiftIds]. */
  @Query("""
      select u.id, u.fullName, count(s), coalesce(sum(s.grandTotal + s.creditReturnAmount), 0)
      from Sale s join s.createdBy u
      where s.completedAt >= :start and s.completedAt < :end and s.status in :statuses and s.shift.id in :shiftIds
      group by u.id, u.fullName
      order by coalesce(sum(s.grandTotal + s.creditReturnAmount), 0) desc
      """)
  List<Object[]> dailyByCreatorForShifts(@Param("start") Instant start, @Param("end") Instant end,
      @Param("statuses") Collection<String> statuses, @Param("shiftIds") Collection<Long> shiftIds);

  /** (id, created_at) read straight from the database for the given sales - the "Needs a store" list's age figures. */
  @Query("select s.id, s.createdAt from Sale s where s.id in :ids")
  List<Object[]> findCreatedAtByIds(@Param("ids") java.util.Collection<Long> ids);
}
