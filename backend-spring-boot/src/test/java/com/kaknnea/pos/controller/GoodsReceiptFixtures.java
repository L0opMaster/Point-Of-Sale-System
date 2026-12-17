package com.kaknnea.pos.controller;

import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.PurchaseOrder;
import com.kaknnea.pos.domain.PurchaseOrderLine;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.Supplier;
import com.kaknnea.pos.dto.PurchasingWorkflowDtos;
import com.kaknnea.pos.repository.PurchaseOrderRepository;
import java.math.BigDecimal;
import java.util.ArrayList;
import java.util.List;
import org.springframework.context.ApplicationContext;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.context.transaction.TestTransaction;

/**
 * Test support for the goods-receipt tests: purchase orders with known ordered / already-received quantities, request
 * builders, and read-only views of the database state. Built on {@link Phase1Fixtures} (stores, products, members,
 * suppliers). {@link #cleanUp()} removes what a COMMITTING test created, children first, and must run before
 * {@link Phase1Fixtures#cleanUp()}.
 */
final class GoodsReceiptFixtures {

    private final PurchaseOrderRepository orders;
    private final JdbcTemplate jdbc;
    private final jakarta.persistence.EntityManager em;
    private final Phase1Fixtures fx;
    private final List<Long> orderIds = new ArrayList<>();

    GoodsReceiptFixtures(ApplicationContext ctx, Phase1Fixtures fx) {
        this.orders = ctx.getBean(PurchaseOrderRepository.class);
        this.jdbc = ctx.getBean(JdbcTemplate.class);
        this.em = ctx.getBean(jakarta.persistence.EntityManager.class);
        this.fx = fx;
    }

    /** A purchase order in {@code status} with one line per {@code (Product, orderedQty, receivedQty)} triple. */
    PurchaseOrder order(Store store, String status, Object... productOrderedReceived) {
        Supplier supplier = fx.supplier();
        PurchaseOrder po = new PurchaseOrder();
        po.setSupplier(supplier);
        po.setStore(store);
        po.setStatus(status);
        po.setTaxRate(BigDecimal.ZERO);
        po.setSubtotal(BigDecimal.ZERO);
        po.setTaxAmount(BigDecimal.ZERO);
        po.setTotalAmount(BigDecimal.ZERO);
        for (int i = 0; i < productOrderedReceived.length; i += 3) {
            PurchaseOrderLine line = new PurchaseOrderLine();
            line.setPurchaseOrder(po);
            line.setProduct((Product) productOrderedReceived[i]);
            line.setOrderedQuantity(new BigDecimal((String) productOrderedReceived[i + 1]));
            line.setReceivedQuantity(new BigDecimal((String) productOrderedReceived[i + 2]));
            line.setUnitCost(new BigDecimal("5"));
            line.setLineTotal(line.getOrderedQuantity().multiply(line.getUnitCost()));
            po.getLines().add(line);
        }
        po = orders.saveAndFlush(po);
        orderIds.add(po.getId());
        return po;
    }

    PurchaseOrderLine lineOf(PurchaseOrder po, Product product) {
        return po.getLines().stream().filter(l -> l.getProduct().getId().equals(product.getId())).findFirst().orElseThrow();
    }

    /** A goods-receipt request: {@code storeId} may be null; lines are {@code (PurchaseOrderLine, qty, unitCost)} triples. */
    PurchasingWorkflowDtos.GoodsReceiptRequest request(PurchaseOrder po, Long storeId, Object... lineQtyCost) {
        PurchasingWorkflowDtos.GoodsReceiptRequest r = new PurchasingWorkflowDtos.GoodsReceiptRequest();
        r.setPurchaseOrderId(po.getId());
        r.setStoreId(storeId);
        List<PurchasingWorkflowDtos.PurchaseDocumentLineRequest> lines = new ArrayList<>();
        for (int i = 0; i < lineQtyCost.length; i += 3) {
            PurchaseOrderLine orderLine = (PurchaseOrderLine) lineQtyCost[i];
            PurchasingWorkflowDtos.PurchaseDocumentLineRequest l = new PurchasingWorkflowDtos.PurchaseDocumentLineRequest();
            l.setPurchaseOrderLineId(orderLine.getId());
            l.setProductId(orderLine.getProduct().getId());
            l.setQuantity(new BigDecimal((String) lineQtyCost[i + 1]));
            l.setUnitCost(new BigDecimal((String) lineQtyCost[i + 2]));
            lines.add(l);
        }
        r.setLines(lines);
        return r;
    }

    // ── what the database holds (read through the JDBC connection, never through entities) ──

    /** In a rolled-back test the service's changes are still pending in the persistence context: write them out first. */
    private void flushIfInTestTransaction() {
        if (TestTransaction.isActive()) {
            em.flush();
        }
    }

    BigDecimal received(PurchaseOrderLine line) {
        flushIfInTestTransaction();
        return jdbc.queryForObject("select received_quantity from purchase_order_lines where id = ?", BigDecimal.class, line.getId());
    }

    String status(PurchaseOrder po) {
        flushIfInTestTransaction();
        return jdbc.queryForObject("select status from purchase_orders where id = ?", String.class, po.getId());
    }

    int receipts(PurchaseOrder po) {
        flushIfInTestTransaction();
        return jdbc.queryForObject("select count(*) from goods_receipts where purchase_order_id = ?", Integer.class, po.getId());
    }

    int receiptLines(PurchaseOrder po) {
        flushIfInTestTransaction();
        return jdbc.queryForObject("select count(*) from goods_receipt_lines where goods_receipt_id in "
                + "(select id from goods_receipts where purchase_order_id = ?)", Integer.class, po.getId());
    }

    int stockRows(Product p, Store s) {
        flushIfInTestTransaction();
        return jdbc.queryForObject("select count(*) from stock_items where product_id = ? and store_id = ?", Integer.class,
                p.getId(), s.getId());
    }

    int grnMovements(Store s) {
        return fx.movements(s, "GRN");
    }

    void cleanUp() {
        for (Long id : orderIds) {
            quietly("delete from purchase_activities where document_type = 'PO' and document_id = " + id);
            quietly("delete from purchase_activities where document_type = 'GRN' and document_id in "
                    + "(select id from goods_receipts where purchase_order_id = " + id + ")");
            quietly("delete from goods_receipt_lines where goods_receipt_id in (select id from goods_receipts where purchase_order_id = " + id + ")");
            quietly("delete from goods_receipts where purchase_order_id = " + id);
            quietly("delete from purchase_order_lines where purchase_order_id = " + id);
            quietly("delete from purchase_orders where id = " + id);
        }
        orderIds.clear();
    }

    private void quietly(String sql) {
        try {
            jdbc.update(sql);
        } catch (Exception ignored) {
            // a row already gone
        }
    }
}
