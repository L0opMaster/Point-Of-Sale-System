package com.kaknnea.pos.service;

import com.kaknnea.pos.domain.Sale;
import com.kaknnea.pos.exception.ApiException;
import jakarta.persistence.EntityManager;
import java.util.List;
import java.util.Locale;
import java.util.Set;
import java.util.function.Supplier;
import java.util.regex.Pattern;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Propagation;
import org.springframework.transaction.annotation.Transactional;

/**
 * Customer-facing document numbers PER STORE (decision 29).
 *
 * <p>A store with an invoice prefix numbers its documents from its own counter: {@code <prefix><value>} with the value zero-padded to 5,
 * and a letter after the prefix for the other kinds (R refund, B bill, C combined bill): {@code A-00007}, {@code A-R00002}. A store with NO
 * prefix - and every one-store shop - keeps today's format and sequence: {@link #next} answers {@code null} and the caller uses the
 * id-derived number it always used. A store's counter is never borrowed by another store: a number is taken only for the document's own
 * store, and only if that store has a prefix.
 *
 * <p>The counter row is taken with an upsert and a {@code FOR UPDATE} read inside the caller's transaction (the pattern of the Z-report
 * number): parallel documents of one store queue on the row, so there is no duplicate and no gap, and a rollback returns the number.
 * The counter is keyed by the prefix text, so a prefix handed from one store to another continues its own sequence and can never repeat a
 * number that exists.
 */
@Service
public class DocumentNumberService {

    public enum Type {
        SALE(""), REFUND("R"), BILL("B"), COMBINED_BILL("C");

        final String tag;

        Type(String tag) {
            this.tag = tag;
        }
    }

    /** What a prefix may look like: 1-20 letters, digits and - _ . / , starting with a letter or digit. */
    private static final Pattern PREFIX = Pattern.compile("[A-Za-z0-9][A-Za-z0-9_./-]{0,19}");
    /** The first letters of today's id-derived numbers: a prefix that could be read as one of them would be rewritten on display. */
    private static final Set<String> RESERVED = Set.of("INV", "SALE", "SR", "TKT", "TICKET", "EST", "PAY", "COLLECT", "BILL", "CBILL", "TK", "ADJ",
            "PO", "GRN", "Z", "DN", "REF", "CN");

    private final EntityManager em;

    public DocumentNumberService(EntityManager em) {
        this.em = em;
    }

    /** The store's prefix, or null when it has none (or no settings row): the current format applies. */
    @Transactional(readOnly = true)
    public String prefixOf(Long storeId) {
        if (storeId == null) {
            return null;
        }
        List<?> rows = em.createNativeQuery("select invoice_prefix from store_settings where store_id = :id").setParameter("id", storeId).getResultList();
        return rows.isEmpty() || rows.get(0) == null || rows.get(0).toString().isBlank() ? null : rows.get(0).toString();
    }

    /**
     * The next number of {@code type} for the store, or {@code null} when the document must keep the current format (no store, or the store
     * has no prefix). Joins the caller's transaction: it must run inside the transaction that saves the document.
     */
    @Transactional(propagation = Propagation.REQUIRED)
    public String next(Long storeId, Type type) {
        String prefix = prefixOf(storeId);
        if (prefix == null) {
            return null;
        }
        em.createNativeQuery("insert into document_counters (prefix, doc_type, last_number) values (:p, :t, 1)"
                        + " on duplicate key update last_number = last_number + 1")
                .setParameter("p", prefix).setParameter("t", type.name()).executeUpdate();
        Number value = (Number) em.createNativeQuery("select last_number from document_counters where prefix = :p and doc_type = :t for update")
                .setParameter("p", prefix).setParameter("t", type.name()).getSingleResult();
        return prefix + type.tag + String.format("%05d", value.longValue());
    }

    /**
     * The next delivery note number, {@code DN-00042} (the format it always had), from a locked counter: parallel notes never get the same
     * number and never skip one; a rollback returns it. The counter was seeded (V180) with the highest number in use, so numbering continues.
     */
    @Transactional(propagation = Propagation.REQUIRED)
    public String nextDeliveryNoteNumber() {
        em.createNativeQuery("insert into document_counters (prefix, doc_type, last_number) values ('DN-', 'DELIVERY_NOTE', 1)"
                        + " on duplicate key update last_number = last_number + 1").executeUpdate();
        Number value = (Number) em.createNativeQuery("select last_number from document_counters where prefix = 'DN-' and doc_type = 'DELIVERY_NOTE' for update")
                .getSingleResult();
        return "DN-" + String.format("%05d", value.longValue());
    }

    /** The sale's number: its store's next sale number, else {@code legacy} (today's number). */
    public String saleNumber(Sale sale, Supplier<String> legacy) {
        String own = next(SaleStores.idOf(sale), Type.SALE);
        return own != null ? own : legacy.get();
    }

    /** A prefix the settings screen may save: valid characters, not a legacy one, and not used by another store (case ignored). */
    @Transactional(readOnly = true)
    public String validatePrefix(String raw, Long forStoreId) {
        String prefix = raw == null ? "" : raw.trim();
        if (prefix.isEmpty()) {
            return null;
        }
        if (!PREFIX.matcher(prefix).matches()) {
            throw new ApiException("The invoice prefix must be 1 to 20 letters, digits or - _ . / and start with a letter or digit");
        }
        String stem = prefix.toUpperCase(Locale.ROOT).replaceAll("[-_./]+$", "");
        if (RESERVED.contains(stem)) {
            throw new ApiException("\"" + prefix + "\" is already the start of another kind of document number; choose another prefix");
        }
        List<?> taken = em.createNativeQuery("select store_id from store_settings where invoice_prefix = :p and store_id <> :id")
                .setParameter("p", prefix).setParameter("id", forStoreId == null ? -1L : forStoreId).getResultList();
        if (!taken.isEmpty()) {
            throw new ApiException("The invoice prefix \"" + prefix + "\" is already used by another store");
        }
        return prefix;
    }
}
