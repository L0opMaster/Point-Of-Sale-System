package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertInstanceOf;
import static org.junit.jupiter.api.Assertions.assertSame;

import com.kaknnea.pos.exception.ApiException;
import java.sql.SQLException;
import java.sql.SQLIntegrityConstraintViolationException;
import org.junit.jupiter.api.Test;
import org.springframework.orm.jpa.JpaSystemException;

/**
 * No database: what the supplier-invoice controller turns a failed create/edit into. The duplicate-number answer is
 * unchanged, the V159 format CHECK becomes the controlled 400 message with no SQL in it, and anything else is rethrown
 * as it was.
 */
class SupplierInvoiceNumberTranslationTest {

    @Test
    void theDuplicateNumber_keepsItsAnswer() {
        RuntimeException failure = new RuntimeException("x", new SQLIntegrityConstraintViolationException(
                "Duplicate entry '5-INV-1' for key 'supplier_invoices.uk_supplier_invoices_supplier_number'", "23000", 1062));
        RuntimeException translated = SupplierInvoiceController.translateNumberConflict(failure);
        assertInstanceOf(ApiException.class, translated);
        assertEquals("This supplier already has a bill with this invoice number", translated.getMessage());
    }

    @Test
    void theFormatCheck_becomesTheApprovedMessage_withoutAnyDatabaseDetail() {
        RuntimeException failure = new JpaSystemException(new RuntimeException("could not execute statement [insert into supplier_invoices ...]",
                new SQLException("Check constraint 'chk_supplier_invoices_number_canonical' is violated.", "HY000", 3819)));
        RuntimeException translated = SupplierInvoiceController.translateNumberConflict(failure);
        assertInstanceOf(ApiException.class, translated);
        assertEquals("Invoice number cannot be empty or start or end with whitespace.", translated.getMessage());
        assertFalse(translated.getMessage().contains("chk_"));
        assertFalse(translated.getMessage().toLowerCase().contains("sql"));
    }

    @Test
    void everythingElse_isRethrownUnchanged() {
        RuntimeException otherCheck = new RuntimeException("x", new SQLException("Check constraint 'chk_v79_ca_amount' is violated.", "HY000", 3819));
        assertSame(otherCheck, SupplierInvoiceController.translateNumberConflict(otherCheck));
        RuntimeException sameNameOtherCode = new RuntimeException("x",
                new SQLException("Check constraint 'chk_supplier_invoices_number_canonical' is violated.", "HY000", 1000));
        assertSame(sameNameOtherCode, SupplierInvoiceController.translateNumberConflict(sameNameOtherCode));
        RuntimeException unrelated = new IllegalStateException("boom");
        assertSame(unrelated, SupplierInvoiceController.translateNumberConflict(unrelated));
    }
}
