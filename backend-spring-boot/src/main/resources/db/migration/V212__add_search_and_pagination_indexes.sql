-- V212: Add search, filter, and pagination indexes across all high-traffic tables.
-- Uses a temporary idempotent helper procedure so existing indexes or optional columns never fail migration.

DELIMITER $$

DROP PROCEDURE IF EXISTS kaknnea_add_idx_if_missing$$
CREATE PROCEDURE kaknnea_add_idx_if_missing(
    IN p_table VARCHAR(64),
    IN p_index VARCHAR(64),
    IN p_cols VARCHAR(255)
)
BEGIN
    DECLARE v_table_exists INT DEFAULT 0;
    DECLARE v_idx_exists INT DEFAULT 0;
    DECLARE v_first_col VARCHAR(64);
    DECLARE v_col_exists INT DEFAULT 0;

    SELECT COUNT(*) INTO v_table_exists
    FROM information_schema.tables
    WHERE table_schema = DATABASE() AND table_name = p_table;

    IF v_table_exists > 0 THEN
        SET v_first_col = TRIM(SUBSTRING_INDEX(p_cols, ',', 1));
        SELECT COUNT(*) INTO v_col_exists
        FROM information_schema.columns
        WHERE table_schema = DATABASE() AND table_name = p_table AND column_name = v_first_col;

        SELECT COUNT(*) INTO v_idx_exists
        FROM information_schema.statistics
        WHERE table_schema = DATABASE() AND table_name = p_table AND index_name = p_index;

        IF v_col_exists > 0 AND v_idx_exists = 0 THEN
            SET @ddl = CONCAT('CREATE INDEX ', p_index, ' ON ', p_table, ' (', p_cols, ')');
            PREPARE stmt FROM @ddl;
            EXECUTE stmt;
            DEALLOCATE PREPARE stmt;
        END IF;
    END IF;
END$$

DELIMITER ;

-- Sales & POS receipts / held tickets
CALL kaknnea_add_idx_if_missing('sales', 'idx_sales_store_created', 'store_id, created_at');
CALL kaknnea_add_idx_if_missing('sales', 'idx_sales_shift_status_created', 'shift_id, status, created_at');
CALL kaknnea_add_idx_if_missing('sales', 'idx_sales_acceptance_status', 'acceptance_status');
CALL kaknnea_add_idx_if_missing('sales', 'idx_sales_customer_created', 'customer_id, created_at');
CALL kaknnea_add_idx_if_missing('sales', 'idx_sales_dining_session', 'dining_session_id');
CALL kaknnea_add_idx_if_missing('sales', 'idx_sales_bill_number', 'bill_number');

-- Products / Catalog
CALL kaknnea_add_idx_if_missing('products', 'idx_products_name_en', 'name_en');
CALL kaknnea_add_idx_if_missing('products', 'idx_products_sellable_active', 'sellable, active');
CALL kaknnea_add_idx_if_missing('products', 'idx_products_type_active', 'product_type, active');
CALL kaknnea_add_idx_if_missing('products', 'idx_products_created_at', 'created_at');

-- Customers & Credit
CALL kaknnea_add_idx_if_missing('customers', 'idx_customers_name_en', 'name_en');
CALL kaknnea_add_idx_if_missing('customers', 'idx_customers_email', 'email');
CALL kaknnea_add_idx_if_missing('customers', 'idx_customers_status_type', 'status, type');
CALL kaknnea_add_idx_if_missing('customers', 'idx_customers_created_at', 'created_at');

-- Inventory & Stock Movements
CALL kaknnea_add_idx_if_missing('stock_movements', 'idx_stock_movements_store_created', 'store_id, created_at');
CALL kaknnea_add_idx_if_missing('stock_movements', 'idx_stock_movements_prod_store_created', 'product_id, store_id, created_at');
CALL kaknnea_add_idx_if_missing('stock_items', 'idx_stock_items_store_product', 'store_id, product_id');

-- Shifts & Payments
CALL kaknnea_add_idx_if_missing('shifts', 'idx_shifts_store_opened', 'store_id, opened_at');
CALL kaknnea_add_idx_if_missing('shifts', 'idx_shifts_status_opened', 'status, opened_at');
CALL kaknnea_add_idx_if_missing('payments', 'idx_payments_store_created', 'store_id, created_at');
CALL kaknnea_add_idx_if_missing('payments', 'idx_payments_customer_created', 'customer_id, created_at');
CALL kaknnea_add_idx_if_missing('payments', 'idx_payments_shift', 'shift_id');

-- Employees, Expenses & Suppliers
CALL kaknnea_add_idx_if_missing('employees', 'idx_employees_store_status', 'store_id, status');
CALL kaknnea_add_idx_if_missing('employees', 'idx_employees_department', 'department');
CALL kaknnea_add_idx_if_missing('employees', 'idx_employees_full_name', 'full_name');
CALL kaknnea_add_idx_if_missing('expenses', 'idx_expenses_store_date', 'store_id, expense_date');
CALL kaknnea_add_idx_if_missing('expenses', 'idx_expenses_status_cat', 'status, category_id');
CALL kaknnea_add_idx_if_missing('suppliers', 'idx_suppliers_name', 'name');
CALL kaknnea_add_idx_if_missing('suppliers', 'idx_suppliers_active', 'active');

-- RBAC & Permissions
CALL kaknnea_add_idx_if_missing('permissions', 'idx_permissions_name', 'name');
CALL kaknnea_add_idx_if_missing('role_permissions', 'idx_role_permissions_role_perm', 'role_id, permission_id');
CALL kaknnea_add_idx_if_missing('user_permissions', 'idx_user_permissions_user_perm', 'user_id, permission_id');
CALL kaknnea_add_idx_if_missing('role_permission_audit', 'idx_role_audit_created', 'created_at');

DROP PROCEDURE IF EXISTS kaknnea_add_idx_if_missing;
