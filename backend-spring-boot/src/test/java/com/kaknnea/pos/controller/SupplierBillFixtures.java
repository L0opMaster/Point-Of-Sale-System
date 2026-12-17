package com.kaknnea.pos.controller;

import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.PurchaseOrderLine;
import com.kaknnea.pos.dto.PurchasingWorkflowDtos;
import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.ArrayList;
import java.util.List;
import org.springframework.context.ApplicationContext;
import org.springframework.jdbc.core.JdbcTemplate;

/**
 * Test support for the direct-supplier-bill receiving tests: request builders and the clean-up of the bills a
 * COMMITTING test created. {@link #cleanUp()} must run before {@link GoodsReceiptFixtures#cleanUp()} and
 * {@link Phase1Fixtures#cleanUp()} (bills reference suppliers, products, stores and orders).
 */
final class SupplierBillFixtures {

    private final JdbcTemplate jdbc;
    private final List<Long> supplierIds = new ArrayList<>();

    SupplierBillFixtures(ApplicationContext ctx) {
        this.jdbc = ctx.getBean(JdbcTemplate.class);
    }

    /**
     * A supplier-bill request. {@code lines} are groups of four: {@code (Product, quantity, unitCost, PurchaseOrderLine
     * or null)} - the last one is the explicit order line the bill line fulfils, or null to leave it to the service.
     */
    PurchasingWorkflowDtos.SupplierInvoiceRequest bill(Long supplierId, Long purchaseOrderId, Long goodsReceiptId,
            Long storeId, String invoiceNumber, Object... lines) {
        supplierIds.add(supplierId);
        PurchasingWorkflowDtos.SupplierInvoiceRequest r = new PurchasingWorkflowDtos.SupplierInvoiceRequest();
        r.setSupplierId(supplierId);
        r.setPurchaseOrderId(purchaseOrderId);
        r.setGoodsReceiptId(goodsReceiptId);
        r.setStoreId(storeId);
        r.setInvoiceNumber(invoiceNumber);
        r.setInvoiceDate(LocalDate.now());
        List<PurchasingWorkflowDtos.PurchaseDocumentLineRequest> out = new ArrayList<>();
        for (int i = 0; i < lines.length; i += 4) {
            PurchasingWorkflowDtos.PurchaseDocumentLineRequest l = new PurchasingWorkflowDtos.PurchaseDocumentLineRequest();
            l.setProductId(((Product) lines[i]).getId());
            l.setQuantity(new BigDecimal((String) lines[i + 1]));
            l.setUnitCost(new BigDecimal((String) lines[i + 2]));
            PurchaseOrderLine orderLine = (PurchaseOrderLine) lines[i + 3];
            l.setPurchaseOrderLineId(orderLine == null ? null : orderLine.getId());
            out.add(l);
        }
        r.setLines(out);
        return r;
    }

    int bills(Long supplierId) {
        return jdbc.queryForObject("select count(*) from supplier_invoices where supplier_id = ?", Integer.class, supplierId);
    }

    int billLines(Long supplierId) {
        return jdbc.queryForObject("select count(*) from supplier_invoice_lines where supplier_invoice_id in "
                + "(select id from supplier_invoices where supplier_id = ?)", Integer.class, supplierId);
    }

    void cleanUp() {
        for (Long supplierId : supplierIds) {
            for (Long invoiceId : jdbc.queryForList("select id from supplier_invoices where supplier_id = ?", Long.class, supplierId)) {
                quietly("delete from purchase_activities where document_type = 'BILL' and document_id = " + invoiceId);
                quietly("delete from supplier_invoice_lines where supplier_invoice_id = " + invoiceId);
                quietly("delete from supplier_invoices where id = " + invoiceId);
            }
        }
        supplierIds.clear();
    }

    private void quietly(String sql) {
        try {
            jdbc.update(sql);
        } catch (Exception ignored) {
            // a row already gone
        }
    }
}
