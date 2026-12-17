package com.kaknnea.pos.service;

import com.kaknnea.pos.domain.Category;
import com.kaknnea.pos.domain.Payment;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.Sale;
import com.kaknnea.pos.domain.SaleLine;
import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.ArrayList;
import java.util.List;

/** Small builders for the financial tests. */
final class FinancialTestData {

    private FinancialTestData() {}

    static BigDecimal d(String v) {
        return new BigDecimal(v);
    }

    static Product product(long id, String name, String currentCost) {
        Product product = new Product();
        product.setId(id);
        product.setNameEn(name);
        product.setNameKm(name);
        product.setSku("SKU" + id);
        product.setCost(d(currentCost));
        Category category = new Category();
        category.setId(10L);
        category.setNameEn("Drinks");
        category.setNameKm("Drinks");
        product.setCategory(category);
        return product;
    }

    /** A line with no invoice discount: taxable = price x qty, tax at {@code taxRate}. */
    static SaleLine line(Product product, String qty, String price, String costAtSale, double taxRate) {
        SaleLine line = new SaleLine();
        line.setProduct(product);
        line.setQuantity(d(qty));
        line.setUnitPrice(d(price));
        line.setLineDiscount(BigDecimal.ZERO);
        BigDecimal total = d(price).multiply(d(qty));
        line.setLineTotal(total);
        line.setTaxRate(taxRate);
        line.setTaxableAmount(total);
        line.setTaxAmount(total.multiply(BigDecimal.valueOf(taxRate)).setScale(2, java.math.RoundingMode.HALF_UP));
        line.setRefundedQuantity(BigDecimal.ZERO);
        line.setCostPriceAtSale(costAtSale == null ? null : d(costAtSale));
        return line;
    }

    static Sale sale(String status, String source, LocalDate day, SaleLine... lines) {
        Sale sale = new Sale();
        sale.setStatus(status);
        sale.setOrderSource(source);
        sale.setOrderDate(day);
        sale.setDeliveryCharge(BigDecimal.ZERO);
        sale.setOtherCharge(BigDecimal.ZERO);
        List<SaleLine> list = new ArrayList<>(List.of(lines));
        sale.setLines(list);
        BigDecimal subtotal = list.stream().map(SaleLine::getLineTotal).reduce(BigDecimal.ZERO, BigDecimal::add);
        BigDecimal tax = list.stream().map(SaleLine::getTaxAmount).reduce(BigDecimal.ZERO, BigDecimal::add);
        sale.setSubtotal(subtotal);
        sale.setDiscountAmount(BigDecimal.ZERO);
        sale.setTaxAmount(tax);
        sale.setGrandTotal(subtotal.add(tax));
        sale.setTotalAmount(subtotal.add(tax));
        sale.setPaidAmount("CREDIT".equals(status) ? BigDecimal.ZERO : subtotal.add(tax));
        sale.setPayments(new ArrayList<>());
        return sale;
    }

    static Payment refundPayment(Sale sale, String amount) {
        Payment payment = new Payment();
        payment.setSale(sale);
        payment.setStatus(Payment.PaymentStatus.REFUNDED);
        payment.setAmount(d(amount).negate());
        sale.getPayments().add(payment);
        return payment;
    }
}
