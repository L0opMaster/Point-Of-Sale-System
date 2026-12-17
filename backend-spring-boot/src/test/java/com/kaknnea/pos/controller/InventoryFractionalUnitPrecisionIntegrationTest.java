package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertAll;
import static org.junit.jupiter.api.Assertions.assertEquals;

import com.kaknnea.pos.domain.Category;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.Register;
import com.kaknnea.pos.domain.StockItem;
import com.kaknnea.pos.domain.Unit;
import com.kaknnea.pos.dto.SaleDtos;
import com.kaknnea.pos.dto.ShiftDtos;
import com.kaknnea.pos.repository.CategoryRepository;
import com.kaknnea.pos.repository.ProductRepository;
import com.kaknnea.pos.repository.RegisterRepository;
import com.kaknnea.pos.repository.StockItemRepository;
import com.kaknnea.pos.repository.StoreRepository;
import com.kaknnea.pos.repository.UnitRepository;
import com.kaknnea.pos.service.SaleService;
import com.kaknnea.pos.service.ShiftService;
import jakarta.persistence.EntityManager;
import jakarta.persistence.PersistenceContext;
import java.math.BigDecimal;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.context.ApplicationContext;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.test.context.TestPropertySource;
import org.springframework.transaction.annotation.Transactional;

/**
 * Measures what the normal paid-sale flow really persists when a product is STOCKED in KG and SOLD in G
 * (units KG factor 1, G factor 0.001; every quantity column is DECIMAL(18,2)). Each test sells N grams of its own
 * product through ShiftService / SaleService (open shift, create, pay), flushes, and reads the stock row, the
 * movement and the sale line back from the database with native SQL - never from the in-memory entities.
 *
 * <p>The assertions state the CORRECT behaviour (the exact converted deduction is applied and recorded), so a rounding loss shows up as
 * a failing assertion; every case also prints one "PRECISION-MEASURED" line with the persisted values. 10 G (0.010 KG) is
 * the control: it is representable at two decimals. The class is rolled back, so it leaves nothing behind.
 */
@SpringBootTest
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class InventoryFractionalUnitPrecisionIntegrationTest {

    private static final String[] CASHIER = {"ROLE_CASHIER", "PERM_POS_SALE"};

    @Autowired private ApplicationContext ctx;
    @Autowired private ShiftService shiftService;
    @Autowired private SaleService saleService;
    @Autowired private RegisterRepository registerRepository;
    @Autowired private StoreRepository storeRepository;
    @Autowired private CategoryRepository categoryRepository;
    @Autowired private ProductRepository productRepository;
    @Autowired private StockItemRepository stockItemRepository;
    @Autowired private UnitRepository unitRepository;
    @PersistenceContext private EntityManager em;

    private record Measured(String gramsSold, String saleUnit, String stockUnit, BigDecimal expectedDeductionKg,
            BigDecimal stockBefore, BigDecimal stockAfter, List<BigDecimal> saleMovements, BigDecimal lineQuantity,
            BigDecimal lineStockDeducted, BigDecimal lineCostPerSaleUnit) {
    }

    @Test
    void sale_3g_fromKgStock() {
        verify(measure("3"));
    }

    @Test
    void sale_5g_fromKgStock() {
        verify(measure("5"));
    }

    @Test
    void sale_7g_fromKgStock() {
        verify(measure("7"));
    }

    @Test
    void sale_10g_fromKgStock_control_representableAtTwoDecimals() {
        verify(measure("10"));
    }

    private void verify(Measured m) {
        BigDecimal movementTotal = m.saleMovements().stream().reduce(BigDecimal.ZERO, BigDecimal::add);
        BigDecimal onHandChange = m.stockAfter().subtract(m.stockBefore());
        assertAll(
                () -> assertEquals(1, m.saleMovements().size(), "one SALE movement for the one line"),
                () -> assertEquals(0, new BigDecimal(m.gramsSold()).compareTo(m.lineQuantity()), "sale line quantity (G)"),
                () -> assertEquals(0, new BigDecimal(m.gramsSold()).compareTo(m.lineStockDeducted()),
                        "line stock_deducted_quantity is kept in sale units (G)"),
                () -> assertEquals(0, m.expectedDeductionKg().negate().compareTo(onHandChange),
                        "on-hand change must be exactly -" + m.expectedDeductionKg().toPlainString() + " KG, was "
                                + onHandChange.toPlainString()),
                () -> assertEquals(0, m.expectedDeductionKg().negate().compareTo(movementTotal),
                        "SALE movement must record exactly -" + m.expectedDeductionKg().toPlainString() + " KG, was "
                                + movementTotal.toPlainString()),
                () -> assertEquals(0, movementTotal.compareTo(onHandChange),
                        "ledger consistency: the movement must equal the change in on-hand (" + movementTotal.toPlainString()
                                + " vs " + onHandChange.toPlainString() + ")"),
                // cost: 10.00 per KG, so one gram costs 0.0100
                () -> assertEquals(0, new BigDecimal("0.0100").compareTo(m.lineCostPerSaleUnit()),
                        "cost snapshot per gram, was " + m.lineCostPerSaleUnit()));
    }

    /** One isolated fixture and one paid sale of {@code grams} G of a product stocked in KG (50.00 KG on hand). */
    private Measured measure(String grams) {
        Unit kg = unitRepository.findByCode("KG").orElseThrow();
        Unit g = unitRepository.findByCode("G").orElseThrow();

        Register register = new Register();
        register.setStore(storeRepository.findAll().get(0));
        register.setCode("FP-" + UUID.randomUUID().toString().substring(0, 8));
        register.setName("Fractional precision");
        register = registerRepository.saveAndFlush(register);
        SeededUsersStoreAccess.grantAll(ctx);

        Category category = new Category();
        category.setNameEn("FP");
        category.setNameKm("FP");
        category.setActive(true);
        category = categoryRepository.save(category);

        String sfx = UUID.randomUUID().toString().substring(0, 8);
        Product product = new Product();
        product.setSku("FP-" + sfx);
        product.setBarcode("FPBC-" + sfx);
        product.setNameEn("Flour " + sfx);
        product.setNameKm("Flour");
        product.setPrice(new BigDecimal("1.00")); // per gram
        product.setCost(new BigDecimal("10.00")); // per KG (the stock unit)
        product.setTaxEnabled(false);
        product.setTaxRate(0);
        product.setActive(true);
        product.setSellable(true);
        product.setTrackInventory(true);
        product.setCategory(category);
        product.setStockUnit(kg);
        product.setSaleUnit(g);
        product = productRepository.saveAndFlush(product);

        StockItem item = new StockItem();
        item.setProduct(product);
        item.setStore(register.getStore());
        item.setQuantity(new BigDecimal("50.00"));
        item.setLowStockThreshold(BigDecimal.ZERO);
        stockItemRepository.saveAndFlush(item);
        BigDecimal before = stockQuantity(product.getId(), register.getStore().getId());

        Long saleId;
        signInAsCashier();
        try {
            ShiftDtos.OpenShiftRequest open = new ShiftDtos.OpenShiftRequest();
            open.setOpeningCash(new BigDecimal("100"));
            open.setRegisterId(register.getId());
            shiftService.open(open);

            SaleDtos.SaleLineRequest line = new SaleDtos.SaleLineRequest();
            line.setProductId(product.getId());
            line.setQuantity(new BigDecimal(grams));
            SaleDtos.SaleCreateRequest create = new SaleDtos.SaleCreateRequest();
            create.setLines(List.of(line));
            saleId = saleService.create(create).getId();

            SaleDtos.PaymentRequest payment = new SaleDtos.PaymentRequest();
            payment.setMethod("CASH");
            payment.setAmount(new BigDecimal(grams)); // 1.00 per gram
            SaleDtos.PayRequest pay = new SaleDtos.PayRequest();
            pay.setPayments(List.of(payment));
            saleService.pay(saleId, pay);
        } finally {
            SecurityContextHolder.clearContext();
        }
        em.flush(); // push every change to MySQL; the reads below are native SQL against what MySQL stored

        BigDecimal after = stockQuantity(product.getId(), register.getStore().getId());
        List<BigDecimal> movements = new ArrayList<>();
        for (Object row : em.createNativeQuery(
                "select quantity from stock_movements where product_id = ?1 and movement_type = 'SALE' order by id")
                .setParameter(1, product.getId()).getResultList()) {
            movements.add((BigDecimal) row);
        }
        Object[] saleLine = (Object[]) em.createNativeQuery(
                "select quantity, stock_deducted_quantity, cost_price_at_sale from sale_lines where sale_id = ?1")
                .setParameter(1, saleId).getSingleResult();

        Measured m = new Measured(grams, g.getCode(), kg.getCode(), new BigDecimal(grams).movePointLeft(3), before, after,
                movements, (BigDecimal) saleLine[0], (BigDecimal) saleLine[1], (BigDecimal) saleLine[2]);
        System.out.println("PRECISION-MEASURED sold=" + grams + " " + m.saleUnit() + " stockUnit=" + m.stockUnit()
                + " expectedDeductionKg=" + m.expectedDeductionKg().toPlainString()
                + " stockBefore=" + before.toPlainString() + " stockAfter=" + after.toPlainString()
                + " onHandChange=" + after.subtract(before).toPlainString()
                + " saleMovements=" + movements + " lineQuantity=" + m.lineQuantity().toPlainString()
                + " lineStockDeducted=" + m.lineStockDeducted().toPlainString()
                + " costPerSaleUnit=" + m.lineCostPerSaleUnit().toPlainString());
        return m;
    }

    private BigDecimal stockQuantity(Long productId, Long storeId) {
        return (BigDecimal) em.createNativeQuery("select quantity from stock_items where product_id = ?1 and store_id = ?2")
                .setParameter(1, productId).setParameter(2, storeId).getSingleResult();
    }

    private static void signInAsCashier() {
        List<SimpleGrantedAuthority> auths = new ArrayList<>();
        for (String a : CASHIER) {
            auths.add(new SimpleGrantedAuthority(a));
        }
        SecurityContextHolder.getContext()
                .setAuthentication(new UsernamePasswordAuthenticationToken("cashier@kaknnea.local", "x", auths));
    }
}
