package com.kaknnea.pos.service;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.SaleLine;
import com.kaknnea.pos.util.TaxCalculator;
import java.math.BigDecimal;
import java.util.List;
import org.junit.jupiter.api.Nested;
import org.junit.jupiter.api.Test;

/**
 * Tax used to be computed by {@code SaleService} itself, which is where this
 * test class comes from; it now lives in {@link TaxCalculator}, shared by
 * SaleService, HeldTicketService and QrOrderService, so the tests exercise it
 * directly — they are pure functions of their arguments and need no mocks.
 *
 * <p>The order of operations under test, per line:
 * <pre>
 *   taxable = lineTotal - share of (invoice discount + reward)
 *   tax     = round2(taxable * that item's own rate)      (half-up)
 *   saleTax = sum of line taxes
 * </pre>
 * with the rate itself decided once, at line creation, by
 * {@link TaxCalculator#effectiveRate}.
 */
class SaleServiceTaxTest {

    private static SaleLine line(String lineTotal, double taxRate) {
        SaleLine line = new SaleLine();
        line.setLineTotal(new BigDecimal(lineTotal));
        line.setTaxRate(taxRate);
        return line;
    }

    private static BigDecimal tax(List<SaleLine> lines, String discount) {
        return TaxCalculator.applyLineTaxes(lines, new BigDecimal(discount));
    }

    private static void assertMoney(String expected, BigDecimal actual) {
        assertEquals(0, new BigDecimal(expected).compareTo(actual), "expected " + expected + " but was " + actual);
    }

    private static Product product(boolean taxEnabled, double taxRate) {
        Product product = new Product();
        product.setTaxEnabled(taxEnabled);
        product.setTaxRate(taxRate);
        return product;
    }

    private static TaxCalculator.TaxContext none() {
        return new TaxCalculator.TaxContext(TaxCalculator.TaxMode.NONE, 0);
    }

    private static TaxCalculator.TaxContext perItem() {
        return new TaxCalculator.TaxContext(TaxCalculator.TaxMode.PER_ITEM, 0);
    }

    private static TaxCalculator.TaxContext global(double rate) {
        return new TaxCalculator.TaxContext(TaxCalculator.TaxMode.GLOBAL, rate);
    }

    /** The rate a NEW line is stamped with, given the shop's Tax Mode and the product's own settings. */
    private static double stampedRate(TaxCalculator.TaxContext context, boolean itemEnabled, double itemRate) {
        SaleLine line = new SaleLine();
        TaxCalculator.stampFromProduct(line, product(itemEnabled, itemRate), context);
        return line.getTaxRate();
    }

    @Nested
    class WhichRateApplies {
        @Test
        void modeNone_isNeverTaxed_evenAnItemWithItsOwnSwitchOn() {
            assertEquals(0.0, stampedRate(none(), true, 0.10));
            assertEquals(0.0, stampedRate(none(), false, 0.10));
        }

        @Test
        void modePerItem_itemOff_isNotTaxed_evenThoughItKeepsARate() {
            assertEquals(0.0, stampedRate(perItem(), false, 0.10));
        }

        @Test
        void modePerItem_itemOn_usesTheItemsOwnRate() {
            assertEquals(0.10, stampedRate(perItem(), true, 0.10));
            assertEquals(0.05, stampedRate(perItem(), true, 0.05));
            assertEquals(0.15, stampedRate(perItem(), true, 0.15));
            assertEquals(0.0, stampedRate(perItem(), true, 0.0));
        }

        @Test
        void modeGlobal_usesTheShopsFlatRate_regardlessOfTheItemsOwnSwitchOrRate() {
            // Coffee (own switch ON, own rate 10%) and Cake (own switch OFF,
            // own rate 10% on file) are both taxed at the shop's 5% — GLOBAL
            // mode ignores each item's own settings entirely.
            assertEquals(0.05, stampedRate(global(0.05), true, 0.10));
            assertEquals(0.05, stampedRate(global(0.05), false, 0.10));
        }

        @Test
        void stampCapturesTheItemsOwnSwitch_separatelyFromTheAppliedRate() {
            SaleLine line = new SaleLine();
            TaxCalculator.stampFromProduct(line, product(true, 0.10), none());

            assertTrue(line.isTaxEnabled(), "the item's own switch is recorded as it was");
            assertEquals(0.0, line.getTaxRate(), "but nothing was applied because the shop's mode is NONE");
        }

        @Test
        void resolveMode_readsWhicheverOfTheTwoSwitchesIsOn() {
            assertEquals(TaxCalculator.TaxMode.NONE,
                    new TaxCalculator.TaxContext(TaxCalculator.TaxMode.NONE, 0).mode());
            assertEquals(TaxCalculator.TaxMode.PER_ITEM, perItem().mode());
            assertEquals(TaxCalculator.TaxMode.GLOBAL, global(0.07).mode());
            assertEquals(0.07, global(0.07).globalRate());
        }
    }

    @Nested
    class PerLineTax {
        @Test
        void sumsEachLinesOwnTaxAtItsOwnRate_noDiscount() {
            // Iced Coffee 3.00 @ 8%, Donuts 6.00 @ 0% (tax-exempt)
            List<SaleLine> lines = List.of(line("3.00", 0.08), line("6.00", 0.0));

            assertMoney("0.24", tax(lines, "0"));
        }

        @Test
        void zeroRateProductContributesNoTax() {
            assertMoney("0", tax(List.of(line("100.00", 0.0)), "0"));
        }

        @Test
        void emptySale_hasNoTaxAndDoesNotDivideByZero() {
            assertMoney("0", tax(List.of(), "0"));
        }

        @Test
        void differentRatesInOneSale_eachLineUsesItsOwnRate() {
            // Coffee 100 @10%, Cake 100 untaxed, Beer 100 @5%, Pizza 100 @15%
            List<SaleLine> lines = List.of(
                    line("100.00", 0.10), line("100.00", 0.0), line("100.00", 0.05), line("100.00", 0.15));

            BigDecimal saleTax = tax(lines, "0");

            assertMoney("10", lines.get(0).getTaxAmount());
            assertMoney("0", lines.get(1).getTaxAmount());
            assertMoney("5", lines.get(2).getTaxAmount());
            assertMoney("15", lines.get(3).getTaxAmount());
            assertMoney("30", saleTax);
            // Subtotal 400 + tax 30 = 430 — NOT 400 x any single rate.
            assertMoney("430", new BigDecimal("400").add(saleTax));
        }

        @Test
        void mixedOrder_zeroFivePercentTenPercentAndUntaxed() {
            // A -> 10%, B -> 5%, C -> 0%, D -> Tax OFF (stamped as 0)
            List<SaleLine> lines = List.of(
                    line("200.00", 0.10), line("100.00", 0.05), line("50.00", 0.0), line("80.00", 0.0));

            assertMoney("25", tax(lines, "0"));
        }

        @Test
        void quantityIsAlreadyInTheLineTotal() {
            // 3 units at 4.50 = 13.50 @ 10%
            assertMoney("1.35", tax(List.of(line("13.50", 0.10)), "0"));
        }
    }

    @Nested
    class DiscountAndRewardBeforeTax {
        @Test
        void discountComesOffBeforeTax() {
            // 100 - 20 = 80 taxable; 80 x 10% = 8; total 88
            List<SaleLine> lines = List.of(line("100.00", 0.10));

            BigDecimal saleTax = tax(lines, "20");

            assertMoney("80", lines.get(0).getTaxableAmount());
            assertMoney("8", saleTax);
            assertMoney("88", new BigDecimal("100").subtract(new BigDecimal("20")).add(saleTax));
        }

        @Test
        void rewardIsJustAnotherDiscount_beforeTax() {
            // The reward's currency value is folded into the discount handed
            // to the calculator (see SaleService#create), so 100 with a 20
            // reward taxes the remaining 80.
            List<SaleLine> lines = List.of(line("100.00", 0.10));

            assertMoney("8", tax(lines, "20"));
        }

        @Test
        void invoiceDiscountIsSpreadOverLinesBeforeTaxing() {
            // Two identical-price lines at different rates; a 10 discount reduces
            // each line's taxable base by its proportional share (50/50 here).
            List<SaleLine> lines = List.of(line("50.00", 0.10), line("50.00", 0.20));

            // 45 x 10% = 4.50, 45 x 20% = 9.00
            assertMoney("13.50", tax(lines, "10"));
        }

        @Test
        void discountIsSpreadOverUntaxedLinesToo() {
            // Coffee 100 @10% + Cake 100 untaxed, discount 20 -> each carries 10.
            List<SaleLine> lines = List.of(line("100.00", 0.10), line("100.00", 0.0));

            assertMoney("9", tax(lines, "20"));
            assertMoney("90", lines.get(0).getTaxableAmount());
            assertMoney("90", lines.get(1).getTaxableAmount());
        }

        @Test
        void discountLargerThanTheSubtotalIsClampedAndNeverProducesNegativeTax() {
            List<SaleLine> lines = List.of(line("10.00", 0.10));

            assertMoney("0", tax(lines, "50"));
            assertMoney("0", lines.get(0).getTaxableAmount());
        }

        @Test
        void sharesAddUpToExactlyTheDiscount_whateverTheLineCount() {
            // 10.00 over three equal lines does not divide evenly in cents.
            List<SaleLine> lines = List.of(line("10.00", 0.10), line("10.00", 0.10), line("10.00", 0.10));

            tax(lines, "10");

            BigDecimal taxable = lines.stream().map(SaleLine::getTaxableAmount).reduce(BigDecimal.ZERO, BigDecimal::add);
            assertMoney("20", taxable);
        }

        @Test
        void perLineExample_thirtyPercentOff_sevenPointFiveTaxOnTheBeer() {
            // Coffee 100-20=80 @10% -> 8; Beer 200-50=150 @5% -> 7.5; Cake 100 untaxed.
            List<SaleLine> lines = List.of(line("80.00", 0.10), line("150.00", 0.05), line("100.00", 0.0));

            assertMoney("15.5", tax(lines, "0"));
        }
    }

    @Nested
    class Rounding {
        @Test
        void eachLinesTaxIsRoundedHalfUp_thenSummed() {
            // 0.05 x 10% = 0.005 -> 0.01 per line; three lines -> 0.03.
            // (Summing first and rounding once would give 0.02.)
            List<SaleLine> lines = List.of(line("0.05", 0.10), line("0.05", 0.10), line("0.05", 0.10));

            BigDecimal saleTax = tax(lines, "0");

            assertMoney("0.01", lines.get(0).getTaxAmount());
            assertMoney("0.03", saleTax);
        }

        @Test
        void saleTaxEqualsTheSumOfTheStoredLineTaxes() {
            List<SaleLine> lines = List.of(line("3.33", 0.075), line("7.77", 0.05), line("1.11", 0.10));

            BigDecimal saleTax = tax(lines, "1.00");

            assertMoney(TaxCalculator.totalTax(lines).toPlainString(), saleTax);
        }
    }

    @Nested
    class FrozenSnapshot {
        @Test
        void recalculatingUsesTheLinesStoredRate_notTheProductsCurrentOne() {
            // A line priced at 10%...
            Product coffee = product(true, 0.10);
            SaleLine line = new SaleLine();
            TaxCalculator.stampFromProduct(line, coffee, perItem());
            line.setLineTotal(new BigDecimal("100.00"));
            assertMoney("10", tax(List.of(line), "0"));

            // ...whose product later moves to 15%: re-running the totals (which
            // held tickets, splits and reward repricing all do) reads the line,
            // not the product.
            coffee.setTaxRate(0.15);
            coffee.setTaxEnabled(false);
            assertMoney("10", tax(List.of(line), "0"));
            assertEquals(0.10, line.getTaxRate());
        }

        @Test
        void lineGrossIsTheFrozenTaxableAmountPlusFrozenTax_whatARefundPaysBack() {
            SaleLine line = line("100.00", 0.10);
            tax(List.of(line), "20"); // taxable 80, tax 8

            assertMoney("88", TaxCalculator.lineGross(line));
        }

        @Test
        void breakdownGroupsTaxedLinesByRate_andOmitsUntaxedOnes() {
            List<SaleLine> lines = List.of(
                    line("100.00", 0.10), line("100.00", 0.0), line("100.00", 0.05), line("50.00", 0.10));
            tax(lines, "0");

            List<TaxCalculator.RateBucket> buckets = TaxCalculator.breakdownByRate(lines);

            assertEquals(2, buckets.size());
            assertEquals(0.05, buckets.get(0).rate());
            assertMoney("5", buckets.get(0).tax());
            assertEquals(0.10, buckets.get(1).rate());
            assertMoney("150", buckets.get(1).taxable());
            assertMoney("15", buckets.get(1).tax());
        }

        @Test
        void breakdownIsEmptyWhenNothingWasTaxed() {
            List<SaleLine> lines = List.of(line("100.00", 0.0));
            tax(lines, "0");

            assertTrue(TaxCalculator.breakdownByRate(lines).isEmpty());
        }
    }

    @Test
    void blendedTaxRate_derivesEffectiveRateForDisplay() {
        // 0.24 tax on 9.00 taxable -> effective ~2.67%, matching a mixed 8%/0% cart.
        assertEquals(0.24 / 9.00, TaxCalculator.blendedTaxRate(new BigDecimal("9.00"), new BigDecimal("0.24")), 0.0001);
    }

    @Test
    void blendedTaxRate_zeroTaxableReturnsZeroWithoutDividingByZero() {
        assertEquals(0.0, TaxCalculator.blendedTaxRate(BigDecimal.ZERO, BigDecimal.ZERO));
        assertFalse(TaxCalculator.blendedTaxRate(BigDecimal.ZERO, BigDecimal.ZERO) > 0);
    }
}
