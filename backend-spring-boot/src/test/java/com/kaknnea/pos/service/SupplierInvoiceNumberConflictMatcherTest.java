package com.kaknnea.pos.service;

import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.sql.SQLIntegrityConstraintViolationException;
import org.junit.jupiter.api.Test;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.transaction.TransactionSystemException;

/**
 * No database: {@link PurchasingWorkflowService#isInvoiceNumberConflict} must say yes ONLY for the database refusing a
 * second bill with the same number for a supplier (the unique index of V158) and no for everything else, so that no
 * unrelated failure is ever turned into a duplicate-number answer.
 */
class SupplierInvoiceNumberConflictMatcherTest {

    private static final String DUPLICATE_NUMBER = "Duplicate entry '5-INV-1' for key 'supplier_invoices.uk_supplier_invoices_supplier_number'";

    @Test
    void theDuplicateNumberKey_isRecognised_asDirectlyThrownByTheRepositoryAtInsert() {
        assertTrue(PurchasingWorkflowService.isInvoiceNumberConflict(new DataIntegrityViolationException("could not execute statement",
                new SQLIntegrityConstraintViolationException(DUPLICATE_NUMBER))));
    }

    @Test
    void theDuplicateNumberKey_isRecognised_behindDeeperWrappers_asThrownByTheCommitTimeFlush() {
        Throwable root = new SQLIntegrityConstraintViolationException(DUPLICATE_NUMBER);
        Throwable hibernate = new RuntimeException("ConstraintViolationException", root);
        Throwable commit = new TransactionSystemException("Could not commit JPA transaction", new RuntimeException("rollback", hibernate));
        assertTrue(PurchasingWorkflowService.isInvoiceNumberConflict(commit));
    }

    @Test
    void anyOtherUniqueKey_isNotRecognised() {
        assertFalse(PurchasingWorkflowService.isInvoiceNumberConflict(new DataIntegrityViolationException("x",
                new SQLIntegrityConstraintViolationException("Duplicate entry 'GRN-1' for key 'goods_receipts.reference_number'"))));
        assertFalse(PurchasingWorkflowService.isInvoiceNumberConflict(new DataIntegrityViolationException("x",
                new SQLIntegrityConstraintViolationException("Duplicate entry '7' for key 'supplier_invoices.PRIMARY'"))));
    }

    @Test
    void aForeignKeyOrNullViolation_isNotRecognised() {
        assertFalse(PurchasingWorkflowService.isInvoiceNumberConflict(new DataIntegrityViolationException("x",
                new SQLIntegrityConstraintViolationException("Cannot add or update a child row: a foreign key constraint fails "
                        + "(`db`.`supplier_invoices`, CONSTRAINT `fk_supplier_invoices_supplier`)"))));
        assertFalse(PurchasingWorkflowService.isInvoiceNumberConflict(new DataIntegrityViolationException("x",
                new SQLIntegrityConstraintViolationException("Column 'invoice_number' cannot be null"))));
    }

    @Test
    void aNonSqlExceptionThatMerelyMentionsTheIndexName_isNotRecognised() {
        assertFalse(PurchasingWorkflowService.isInvoiceNumberConflict(
                new IllegalStateException("Duplicate entry for key uk_supplier_invoices_supplier_number")));
    }

    @Test
    void nothingAndUnrelatedFailures_areNotRecognised() {
        assertFalse(PurchasingWorkflowService.isInvoiceNumberConflict(null));
        assertFalse(PurchasingWorkflowService.isInvoiceNumberConflict(new RuntimeException("boom")));
        assertFalse(PurchasingWorkflowService.isInvoiceNumberConflict(new org.springframework.security.access.AccessDeniedException("no")));
    }
}
