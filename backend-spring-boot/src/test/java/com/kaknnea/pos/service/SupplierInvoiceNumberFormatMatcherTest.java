package com.kaknnea.pos.service;

import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.sql.SQLException;
import java.sql.SQLIntegrityConstraintViolationException;
import org.junit.jupiter.api.Test;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.orm.jpa.JpaSystemException;
import org.springframework.transaction.TransactionSystemException;

/**
 * No database: {@link PurchasingWorkflowService#isInvoiceNumberFormatViolation} must say yes ONLY for MySQL error 3819
 * that names the V159 constraint, and no for everything else - so that no unrelated failure is ever turned into the
 * invoice-number format answer, and the duplicate-number matcher keeps its own meaning.
 */
class SupplierInvoiceNumberFormatMatcherTest {

    private static final String CHECK_MESSAGE = "Check constraint 'chk_supplier_invoices_number_canonical' is violated.";
    private static final String DUPLICATE_NUMBER = "Duplicate entry '5-INV-1' for key 'supplier_invoices.uk_supplier_invoices_supplier_number'";

    private static SQLException checkViolation() {
        return new SQLException(CHECK_MESSAGE, "HY000", 3819);
    }

    @Test
    void theCheckViolation_isRecognised_asThrownDirectly() {
        assertTrue(PurchasingWorkflowService.isInvoiceNumberFormatViolation(checkViolation()));
    }

    @Test
    void theCheckViolation_isRecognised_behindTheWrappersOfCreateAndOfTheCommitTimeFlush() {
        // create: the repository insert; edit: the flush at commit - both reach the controller wrapped
        assertTrue(PurchasingWorkflowService.isInvoiceNumberFormatViolation(
                new JpaSystemException(new RuntimeException("could not execute statement", checkViolation()))));
        assertTrue(PurchasingWorkflowService.isInvoiceNumberFormatViolation(new TransactionSystemException(
                "Could not commit JPA transaction", new RuntimeException("rollback", new RuntimeException("hibernate", checkViolation())))));
    }

    @Test
    void aDifferentErrorCode_isNotRecognised_evenWithTheSameConstraintName() {
        assertFalse(PurchasingWorkflowService.isInvoiceNumberFormatViolation(new SQLException(CHECK_MESSAGE, "HY000", 1062)));
        assertFalse(PurchasingWorkflowService.isInvoiceNumberFormatViolation(new SQLException(CHECK_MESSAGE, "HY000", 0)));
    }

    @Test
    void aDifferentCheckConstraint_isNotRecognised() {
        assertFalse(PurchasingWorkflowService.isInvoiceNumberFormatViolation(
                new SQLException("Check constraint 'chk_v79_ca_amount' is violated.", "HY000", 3819)));
        assertFalse(PurchasingWorkflowService.isInvoiceNumberFormatViolation(new SQLException("Check constraint is violated.", "HY000", 3819)));
    }

    @Test
    void unrelatedSqlErrors_areNotRecognised() {
        assertFalse(PurchasingWorkflowService.isInvoiceNumberFormatViolation(new SQLException("Deadlock found", "40001", 1213)));
        assertFalse(PurchasingWorkflowService.isInvoiceNumberFormatViolation(new SQLException(null, "HY000", 3819)));
        assertFalse(PurchasingWorkflowService.isInvoiceNumberFormatViolation(new SQLIntegrityConstraintViolationException(
                "Cannot add or update a child row: a foreign key constraint fails (`db`.`supplier_invoices`, CONSTRAINT `fk_supplier_invoices_supplier`)",
                "23000", 1452)));
    }

    @Test
    void aNonSqlExceptionThatMerelyMentionsTheConstraint_isNotRecognised() {
        assertFalse(PurchasingWorkflowService.isInvoiceNumberFormatViolation(
                new IllegalStateException("Check constraint 'chk_supplier_invoices_number_canonical' is violated.")));
    }

    @Test
    void nothingAndUnrelatedFailures_areNotRecognised() {
        assertFalse(PurchasingWorkflowService.isInvoiceNumberFormatViolation(null));
        assertFalse(PurchasingWorkflowService.isInvoiceNumberFormatViolation(new RuntimeException("boom")));
        assertFalse(PurchasingWorkflowService.isInvoiceNumberFormatViolation(new DataIntegrityViolationException("x")));
    }

    @Test
    void aLongerNameThatMerelyStartsOrEndsWithTheConstraintName_isNotRecognised() {
        for (String other : new String[] {"chk_supplier_invoices_number_canonical_v2", "chk_supplier_invoices_number_canonical2",
                "xchk_supplier_invoices_number_canonical", "old_chk_supplier_invoices_number_canonical", "chk_supplier_invoices_number_canonical$x"}) {
            assertFalse(PurchasingWorkflowService.isInvoiceNumberFormatViolation(
                    new SQLException("Check constraint '" + other + "' is violated.", "HY000", 3819)), other);
        }
    }

    @Test
    void theWholeNameIsRecognised_whateverTheQuotingAroundItOrTheWordsBeside() {
        for (String message : new String[] {CHECK_MESSAGE, "Check constraint `chk_supplier_invoices_number_canonical` is violated.",
                "Check constraint \"chk_supplier_invoices_number_canonical\" is violated.",
                "Check constraint chk_supplier_invoices_number_canonical is violated.",
                "Check constraint 'chk_supplier_invoices_number_canonical' is violated. (and more text)"}) {
            assertTrue(PurchasingWorkflowService.isInvoiceNumberFormatViolation(new SQLException(message, "HY000", 3819)), message);
        }
    }

    @Test
    void aVeryDeepChain_isCutOffAfterTwelveCauses_andACyclicChainDoesNotLoopForever() {
        Throwable deep = checkViolation();
        for (int i = 0; i < 12; i++) {
            deep = new RuntimeException("wrapper " + i, deep);
        }
        assertFalse(PurchasingWorkflowService.isInvoiceNumberFormatViolation(deep), "the violation is the 13th cause: out of reach by design");
        Throwable shallow = checkViolation();
        for (int i = 0; i < 11; i++) {
            shallow = new RuntimeException("wrapper " + i, shallow);
        }
        assertTrue(PurchasingWorkflowService.isInvoiceNumberFormatViolation(shallow), "the 12th cause is still seen");
        RuntimeException cyclic = new RuntimeException("a");
        RuntimeException other = new RuntimeException("b", cyclic);
        cyclic.initCause(other);
        assertFalse(PurchasingWorkflowService.isInvoiceNumberFormatViolation(cyclic));
    }

    @Test
    void theTwoMatchers_doNotOverlap() {
        SQLException duplicate = new SQLIntegrityConstraintViolationException(DUPLICATE_NUMBER, "23000", 1062);
        assertTrue(PurchasingWorkflowService.isInvoiceNumberConflict(duplicate));
        assertFalse(PurchasingWorkflowService.isInvoiceNumberFormatViolation(duplicate));
        assertTrue(PurchasingWorkflowService.isInvoiceNumberFormatViolation(checkViolation()));
        assertFalse(PurchasingWorkflowService.isInvoiceNumberConflict(checkViolation()));
    }
}
