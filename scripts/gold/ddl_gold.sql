/*
DDL Script: Create Gold Tables MySQL Version (Simplified for Temp Table Loading)

Script Purpose:
This script creates simplified physical tables for the Gold layer optimized
for loading from Silver temporary tables containing only changed data.

Key Simplifications:
- No hash-based change detection (Silver temp tables pre-filter changes)
- Minimal audit columns (essential tracking only)
- Optimized for fast loading from Silver temp tables
- SCD Type 2 for Customer (historical tracking with minimal overhead)
- SCD Type 1 for Product (current state only)

Benefits:
- Faster Gold layer loading (no hash calculations)
- Simplified ETL logic (temp tables contain only changes)
- Reduced storage overhead
- Easier maintenance and debugging
*/

-- Use the gold database
USE gold;

-- Drop existing views/tables.
DROP VIEW IF EXISTS vw_gold_data_quality;
DROP VIEW IF EXISTS vw_referential_integrity;
DROP TABLE IF EXISTS fact_sales;
DROP TABLE IF EXISTS dim_customers;
DROP TABLE IF EXISTS dim_products;


-- Customer Dimension Table: SCD Type 2 (Simplified)

CREATE TABLE dim_customers (
    -- Surrogate key. (auto-increment for SCD Type 2)
    customer_surrogate_key BIGINT AUTO_INCREMENT PRIMARY KEY,

    -- Business key (natural key from source).
    customer_id     INT NOT NULL,
    customer_number VARCHAR(50) NOT NULL,

    -- Business attributes (tracked for changes)
    first_name      VARCHAR(100),
    last_name       VARCHAR(100),
    country         VARCHAR(100),
    marital_status  VARCHAR(50),
    gender          VARCHAR(20),
    birthdate       DATE,
    create_date     DATE,

    -- SCD Type 2 essential columns only
    effective_start_date DATE NOT NULL,
    effective_end_date   DATE DEFAULT NULL,
    is_current           BOOLEAN DEFAULT TRUE,

    -- Minimal audit columns
    last_modified DATETIME DEFAULT NOW() ON UPDATE NOW(), -- Track when Gold record was last modified
    source_system VARCHAR(20) DEFAULT 'INTEGRATED',

    -- Essential indexes for performance
    INDEX idx_customer_id (customer_id),
    INDEX idx_customer_number (customer_number),
    INDEX idx_current_records (is_current),
    INDEX idx_effective_dates (effective_start_date, effective_end_date),
    INDEX idx_last_modified (last_modified),

    -- Unique constraint for current records
    UNIQUE KEY uk_customer_current (customer_id, is_current)
);


-- Product Dimension Table: SCD Type 1 (Simplified)

CREATE TABLE dim_products (
    -- Surrogate key (auto-increment)
    product_surrogate_key BIGINT AUTO_INCREMENT PRIMARY KEY,

    -- Business key (natural key from source)
    product_id      INT NOT NULL UNIQUE,
    product_number  VARCHAR(50) NOT NULL UNIQUE,

    -- Business attributes (overwritten with latest values)
    product_name VARCHAR(200),
    category_id VARCHAR(50),
    category VARCHAR(100),
    subcategory VARCHAR(100),
    maintenance VARCHAR(50),
    cost DECIMAL (10,2),
    product_line VARCHAR(100),
    start_date DATE,

    -- Minimal audit columns
    last_modified DATETIME DEFAULT NOW() ON UPDATE NOW(), -- Track when Gold record was last modified
    source_system VARCHAR(20) DEFAULT 'INTEGRATED',
    is_active BOOLEAN DEFAULT TRUE,

    -- Essential indexes for performance
    INDEX idx_product_number (product_number),
    INDEX idx_category (category),
    INDEX idx_product_line (product_line),
    INDEX idx_last_modified (last_modified),
    INDEX idx_active_products (is_active),
    INDEX idx_cost (cost)
);



-- Fact Table: Sales Facts (Simplified)

CREATE TABLE fact_sales (
    -- Fact table surrogate key
    sales_surrogate_key BIGINT AUTO_INCREMENT PRIMARY KEY,

    -- Foreign keys to dimension tables (surrogate keys)
    customer_surrogate_key BIGINT NOT NULL,
    product_surrogate_key BIGINT NOT NULL,

    -- Business keys for reference and debugging
    order_number VARCHAR(50) NOT NULL,
    customer_id INT NOT NULL,
    product_number VARCHAR(50) NOT NULL,

    -- Date dimensions (could be separate date dimension in advanced setup)
    order_date DATE,
    shipping_date DATE,
    due_date DATE,

    -- Measures/Facts
    sales_amount DECIMAL (12,2),
    quantity INT,
    price DECIMAL (10,2),

    -- Derived measures (calculated during ETL)
    extended_price DECIMAL (12,2) GENERATED ALWAYS AS (quantity * price) STORED,

    -- Minimal audit columns
    last_modified DATETIME DEFAULT NOW() ON UPDATE NOW(), -- Track when Gold record was last modified

    -- Essential indexes for performance
    INDEX idx_customer_key (customer_surrogate_key),
    INDEX idx_product_key (product_surrogate_key),
    INDEX idx_order_number (order_number),
    INDEX idx_order_date (order_date),
    INDEX idx_sales_amount (sales_amount),
    INDEX idx_customer_product (customer_surrogate_key, product_surrogate_key),
    INDEX idx_date_range (order_date, shipping_date),
    INDEX idx_last_modified (last_modified),

    -- Foreign key constraints
    CONSTRAINT fk_fact_customer
        FOREIGN KEY (customer_surrogate_key)
        REFERENCES dim_customers(customer_surrogate_key),

    CONSTRAINT fk_fact_product
        FOREIGN KEY (product_surrogate_key)
        REFERENCES dim_products (product_surrogate_key),

    -- Business rule constraints
    CONSTRAINT chk_positive_quantity CHECK (quantity >= 0),
    CONSTRAINT chk_positive_price CHECK (price >= 0),
    CONSTRAINT chk_positive_sales CHECK (sales_amount >= 0)
);


-- Data Quality and Monitoring Views (ESSENTIAL)


-- Data quality monitoring (VALUABLE Complex aggregations across tables)
CREATE VIEW vw_gold_data_quality AS
    SELECT
        'Customer Dimension' as table_name,
        COUNT(*) as total_records,
        COUNT(DISTINCT customer_id) as unique_customers,
        SUM(CASE WHEN is_current = TRUE THEN 1 ELSE 0 END) as current_records,
        SUM(CASE WHEN is_current = FALSE THEN 1 ELSE 0 END) as historical_records,
        COUNT(DISTINCT CASE WHEN is_current = TRUE THEN customer_id END) as current_unique_customers,
        MAX(last_modified) as latest_update
    FROM dim_customers

    UNION ALL

    SELECT
        'Product Dimension' as table_name,
        COUNT(*) as total_records,
        COUNT(DISTINCT product_id) as unique_products,
        COUNT(*) as current_records, -- SCD1 always current
        0 as historical_records, -- SCD1 no history
        COUNT(DISTINCT product_id) as current_unique_products,
        MAX(last_modified) as latest_update
    FROM dim_products

    UNION ALL

    SELECT
        'Fact Sales' as table_name,
        COUNT(*) as total_records,
        COUNT(DISTINCT order_number) as unique_orders,
        COUNT(*) as current_records,
        0 as historical_records,
        COUNT(DISTINCT CONCAT(customer_surrogate_key, '_', product_surrogate_key)) as unique_cust_prod_combinations,
        MAX(last_modified) as latest_update
    FROM fact_sales;

-- Referential integrity monitoring (VALUABLE Complex validation logic)
CREATE VIEW vw_referential_integrity AS
    SELECT
        'Orphaned Customers in Facts' as check_name,
        COUNT(*) as violation_count
    FROM fact_sales f
    LEFT JOIN dim_customers c ON f.customer_surrogate_key = c.customer_surrogate_key
    WHERE c.customer_surrogate_key IS NULL

    UNION ALL

    SELECT
        'Orphaned Products in Facts' as check_name,
        COUNT(*) as violation_count
    FROM fact_sales f
    LEFT JOIN dim_products p ON f.product_surrogate_key = p.product_surrogate_key
    WHERE p.product_surrogate_key IS NULL

    UNION ALL

    SELECT
        'Multiple Current Customer Records' as check_name,
        COUNT(*) as violation_count
    FROM (
        SELECT customer_id, COUNT(*) as current_count
        FROM dim_customers
        WHERE is_current = TRUE
        GROUP BY customer_id
        HAVING COUNT(*) > 1
    ) violations;

-- Show Created Objects
SELECT 'Gold Layer Tables Created:' AS message;
SHOW TABLES;