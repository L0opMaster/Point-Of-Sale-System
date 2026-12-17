package com.kaknnea.pos.service;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.domain.Payment;
import org.junit.jupiter.api.Test;

class SalePaymentMethodTest {

    @Test
    void acceptsEveryPosAndFinancePaymentMethod() {
        assertEquals("CASH", SaleService.normalizePaymentMethod("cash"));
        assertEquals("KHQR", SaleService.normalizePaymentMethod("ABA_KHQR"));
        assertEquals("ABA", SaleService.normalizePaymentMethod("aba_pay"));
        assertEquals("WING", SaleService.normalizePaymentMethod("wing"));
        assertEquals("ACLEDA", SaleService.normalizePaymentMethod("acleda"));
        assertEquals("TRUE_MONEY", SaleService.normalizePaymentMethod("TrueMoney"));
        assertEquals("CHECK", SaleService.normalizePaymentMethod("cheque"));
        assertEquals("CARD", SaleService.normalizePaymentMethod("credit_card"));
        assertEquals("BANK_TRANSFER", SaleService.normalizePaymentMethod("bank_transfer"));
        assertEquals("OTHER", SaleService.normalizePaymentMethod("other"));

        assertEquals(Payment.PaymentMethod.ACLEDA, SaleService.toPaymentEnum("ACLEDA"));
        assertEquals(Payment.PaymentMethod.TRUE_MONEY, SaleService.toPaymentEnum("TRUE_MONEY"));
        assertEquals(Payment.PaymentMethod.CHECK, SaleService.toPaymentEnum("CHECK"));
        assertEquals(Payment.PaymentMethod.OTHER, SaleService.toPaymentEnum("OTHER"));
    }

    @Test
    void refusesUnknownOrBlankMethods() {
        assertThrows(ApiException.class, () -> SaleService.normalizePaymentMethod("BITCOIN"));
        assertThrows(ApiException.class, () -> SaleService.normalizePaymentMethod("GOLD"));
        assertThrows(ApiException.class, () -> SaleService.normalizePaymentMethod("  "));
    }
}
