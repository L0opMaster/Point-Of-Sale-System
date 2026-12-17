-- Flyway V219: Enforce DB-level uniqueness on products.barcode (H-12)
-- Safely disambiguates any legacy duplicate barcodes before adding the UNIQUE constraint.

UPDATE products p
JOIN (
    SELECT id, barcode,
           ROW_NUMBER() OVER (PARTITION BY barcode ORDER BY id ASC) AS rn
    FROM products
    WHERE barcode IS NOT NULL AND barcode <> ''
) dup ON p.id = dup.id
SET p.barcode = CONCAT(LEFT(p.barcode, 45), '-DUP-', p.id)
WHERE dup.rn > 1;

ALTER TABLE products
    ADD CONSTRAINT uq_products_barcode UNIQUE (barcode);
