package com.kaknnea.pos.repository;

import com.kaknnea.pos.domain.SupplierInvoice;
import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.List;
import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.JpaSpecificationExecutor;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

public interface SupplierInvoiceRepository extends JpaRepository<SupplierInvoice, Long>, JpaSpecificationExecutor<SupplierInvoice> {
    boolean existsByLinesProductId(Long productId);

    /**
     * How many bills of {@code supplierId} already carry {@code invoiceNumber}, in any status (a VOID bill still reserves
     * its number). Compared trimmed and case-insensitively - what the column's default collation does anyway, and what
     * the unique index of V158 on (supplier_id, invoice_number) does. {@code invoiceNumber} is the already-trimmed
     * request value. This is the friendly early check: two simultaneous requests can both pass it, and it is that
     * database unique index which stops the second writer.
     */
    @Query("select count(i) from SupplierInvoice i where i.supplier.id = :supplierId "
            + "and lower(trim(i.invoiceNumber)) = lower(:invoiceNumber)")
    long countByNumberForSupplier(@Param("supplierId") Long supplierId, @Param("invoiceNumber") String invoiceNumber);

    /** Same, ignoring the bill being edited. */
    @Query("select count(i) from SupplierInvoice i where i.supplier.id = :supplierId and i.id <> :excludeId "
            + "and lower(trim(i.invoiceNumber)) = lower(:invoiceNumber)")
    long countByNumberForSupplierExcluding(@Param("supplierId") Long supplierId,
            @Param("invoiceNumber") String invoiceNumber, @Param("excludeId") Long excludeId);

    @Query("""
            select i from SupplierInvoice i
            join fetch i.supplier
            where i.outstandingAmount > 0
            order by i.dueDate asc nulls last, i.invoiceDate asc, i.id asc
            """)
    List<SupplierInvoice> findOpenPayables(Pageable pageable);

    /** {@link #findOpenPayables} for the bills tagged to one store. */
    @Query("""
            select i from SupplierInvoice i
            join fetch i.supplier
            where i.outstandingAmount > 0 and i.store.id = :storeId
            order by i.dueDate asc nulls last, i.invoiceDate asc, i.id asc
            """)
    List<SupplierInvoice> findOpenPayablesInStore(@org.springframework.data.repository.query.Param("storeId") Long storeId, Pageable pageable);

    /** Open bills per store: (store id or null for company-wide, outstanding, total, count). */
    @Query("""
            select i.store.id, coalesce(sum(i.outstandingAmount), 0), coalesce(sum(i.totalAmount), 0), count(i)
            from SupplierInvoice i
            where i.outstandingAmount > 0
            group by i.store.id
            """)
    List<Object[]> summarizeOpenPayablesByStore();

    @Query("""
            select i from SupplierInvoice i
            join fetch i.supplier
            where i.store.id = :storeId
            order by i.createdAt desc, i.id desc
            """)
    List<SupplierInvoice> findRecentForLedgerInStore(@org.springframework.data.repository.query.Param("storeId") Long storeId, Pageable pageable);

    @Query("select count(i) from SupplierInvoice i where i.outstandingAmount > 0")
    long countOpenPayables();

    @Query("select coalesce(sum(i.outstandingAmount), 0) from SupplierInvoice i where i.outstandingAmount > 0")
    BigDecimal sumOpenPayableOutstanding();

    @Query("select coalesce(sum(i.totalAmount), 0) from SupplierInvoice i where i.outstandingAmount > 0")
    BigDecimal sumOpenPayableTotal();

    @Query("select coalesce(sum(i.outstandingAmount), 0) from SupplierInvoice i where i.outstandingAmount > 0 and i.invoiceDate < :today")
    BigDecimal sumOverdueOpenPayables(LocalDate today);

    @Query("""
            select i.supplier.id, coalesce(sum(i.outstandingAmount), 0)
            from SupplierInvoice i
            where i.outstandingAmount > 0
            group by i.supplier.id
            """)
    List<Object[]> summarizeOpenPayablesBySupplier();

    /** {@link #summarizeOpenPayablesBySupplier} for the bills tagged to one store (a bill with no store is company-wide and not in it). */
    @Query("""
            select i.supplier.id, coalesce(sum(i.outstandingAmount), 0)
            from SupplierInvoice i
            where i.outstandingAmount > 0 and i.store.id = :storeId
            group by i.supplier.id
            """)
    List<Object[]> summarizeOpenPayablesBySupplierInStore(@org.springframework.data.repository.query.Param("storeId") Long storeId);

    @Query("""
            select coalesce(sum(i.outstandingAmount), 0)
            from SupplierInvoice i
            where i.supplier.id = :supplierId
              and i.outstandingAmount > 0
            """)
    BigDecimal sumOpenPayablesBySupplierId(Long supplierId);

    @Query("""
            select i from SupplierInvoice i
            join fetch i.supplier
            left join fetch i.store
            where i.invoiceDate >= :from
              and i.invoiceDate <= :to
            order by i.invoiceDate asc, i.id asc
            """)
    List<SupplierInvoice> findReportInvoices(LocalDate from, LocalDate to);

    @Query("""
            select i from SupplierInvoice i
            join fetch i.supplier
            order by i.createdAt desc, i.id desc
            """)
    List<SupplierInvoice> findRecentForLedger(Pageable pageable);

    @Query("""
            select i.status, line.quantity, i.invoiceNumber, i.createdAt
            from SupplierInvoice i
            join i.lines line
            where line.product.id = :productId
            order by i.createdAt desc, i.id desc
            """)
    List<Object[]> findProductHistoryRows(Long productId);
}
