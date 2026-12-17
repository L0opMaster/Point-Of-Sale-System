-- Employee departments and positions as managed lists (the employee form picks from them instead of typing free text).
-- An employee keeps its department / position as plain text (employees.department / employees.position), so nothing about
-- existing employees changes; these tables only hold the choices offered.

CREATE TABLE departments (
    id          BIGINT AUTO_INCREMENT PRIMARY KEY,
    name        VARCHAR(120) NOT NULL,
    code        VARCHAR(40),
    description VARCHAR(255),
    is_active   BOOLEAN NOT NULL DEFAULT TRUE,
    created_at  DATETIME(6) NOT NULL,
    updated_at  DATETIME(6),
    CONSTRAINT uk_departments_name UNIQUE (name)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE positions (
    id            BIGINT AUTO_INCREMENT PRIMARY KEY,
    title         VARCHAR(120) NOT NULL,
    code          VARCHAR(40),
    department_id BIGINT NULL,
    description   VARCHAR(255),
    is_active     BOOLEAN NOT NULL DEFAULT TRUE,
    created_at    DATETIME(6) NOT NULL,
    updated_at    DATETIME(6),
    CONSTRAINT uk_positions_title UNIQUE (title),
    CONSTRAINT fk_positions_department FOREIGN KEY (department_id) REFERENCES departments (id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE INDEX idx_positions_department ON positions (department_id);

INSERT INTO departments (name, code, description, is_active, created_at) VALUES
('FOH',        'FOH',  'Front of house: floor, tables and cashiers',  TRUE, NOW(6)),
('BOH',        'BOH',  'Back of house: kitchen and preparation',      TRUE, NOW(6)),
('Inventory',  'INV',  'Stock, receiving and purchasing',             TRUE, NOW(6)),
('Management', 'MGMT', 'Store and company management',                TRUE, NOW(6)),
('Accounting', 'ACC',  'Finance and bookkeeping',                     TRUE, NOW(6));

INSERT INTO positions (title, code, department_id, description, is_active, created_at)
SELECT p.title, p.code, d.id, p.description, TRUE, NOW(6)
FROM (
    SELECT 'Cashier'         AS title, 'CASH' AS code, 'FOH'        AS dept, 'Takes payments at the register' AS description
    UNION ALL SELECT 'Store Manager',   'SMGR', 'Management', 'Runs a store'
    UNION ALL SELECT 'Waiter',          'WAIT', 'FOH',        'Serves tables'
    UNION ALL SELECT 'Chef',            'CHEF', 'BOH',        'Prepares food'
    UNION ALL SELECT 'Inventory Clerk', 'INVC', 'Inventory',  'Receives and counts stock'
    UNION ALL SELECT 'Supervisor',      'SUPV', 'Management', 'Supervises a shift'
    UNION ALL SELECT 'Admin',           'ADMN', 'Management', 'Back-office administration'
) p
JOIN departments d ON d.name = p.dept;
