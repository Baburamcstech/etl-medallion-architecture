/*DDL Script: Create Silver Tables MySQL Version (Simplified Incremental Loading)

Script Purpose:
This script creates tables in the 'silver' database with simplified schema
 for efficient incremental loading using last_modified date comparison.
 It includes essential indexes for performance and basic data quality monitoring.
The design focuses on simplicity and efficiency for ETL processes.

Usage:
Run this script to create simplified Silver tables
Use last_modified date comparison for incremental ETL

*/

-- Use the silver database
USE silver;

-- CRM Customer Info Table (Simplified)

DROP TABLE IF EXISTS crm_cust_info;

CREATE TABLE crm_cust_info (
    cst_id INT NOT NULL,
    cst_key VARCHAR(50) NOT NULL,
    cst_firstname VARCHAR(50),
    cst_lastname VARCHAR(50),
    cst_marital_status VARCHAR(50),
    cst_gndr VARCHAR(50),
    cst_create_date DATE,
    last_modified DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    source_system VARCHAR(20) DEFAULT 'CRM',
    PRIMARY KEY (cst_id),
    UNIQUE KEY uk_cst_key (cst_key),
    INDEX idx_last_modified (last_modified),
    INDEX idx_source_system (source_system)
);


-- CRM Product Info Table (Simplified)

DROP TABLE IF EXISTS crm_prd_info;

CREATE TABLE crm_prd_info (
prd_id INT NOT NULL,
cat_id VARCHAR(50),
prd_key VARCHAR(50) NOT NULL,
prd_nm VARCHAR(100), -- Increased size for longer product names
prd_cost DECIMAL(10,2), -- Changed to DECIMAL for currency
prd_line VARCHAR(50),
prd_start_dt DATE,
prd_end_dt DATE,

-- Simplified change tracking columns
last_modified DATETIME NOT NULL DEFAULT NOW() ON UPDATE NOW(), -- Track when record was last changed
source_system VARCHAR(20) DEFAULT 'CRM', -- Track data origin for lineage

-- Primary key and indexes
PRIMARY KEY (prd_id),
UNIQUE KEY uk_prd_key_start_dt (prd_key, prd_start_dt), -- Composite key for SCD
INDEX idx_prd_key (prd_key),
INDEX idx_last_modified (last_modified), -- Essential for incremental loading
INDEX idx_source_system (source_system),
INDEX idx_active_products (prd_end_dt) -- For filtering active products
);

-- CRM Sales Details Table (Simplified)

DROP TABLE IF EXISTS crm_sales_details;

CREATE TABLE crm_sales_details (
sls_ord_num VARCHAR(50) NOT NULL,
sls_prd_key VARCHAR(50) NOT NULL,
sls_cust_id INT NOT NULL,
sls_order_dt DATE,
sls_ship_dt DATE,
sls_due_dt DATE,
sls_sales DECIMAL (12,2), -- Changed to DECIMAL for currency
sls_quantity INT,
sls_price DECIMAL (10,2), -- Changed to DECIMAL for currency

-- Simplified change tracking columns
last_modified DATETIME NOT NULL DEFAULT NOW() ON UPDATE NOW(), -- Track when record was last changed
source_system VARCHAR(20) DEFAULT 'CRM', -- Track data origin for lineage

-- Primary key and indexes
PRIMARY KEY (sls_ord_num, sls_prd_key), -- Composite primary key
INDEX idx_sls_cust_id (sls_cust_id),
INDEX idx_sls_order_dt (sls_order_dt),
INDEX idx_last_modified (last_modified), -- Essential for incremental loading
INDEX idx_source_system (source_system)
);

-- ERP Location Table (Simplified)

DROP TABLE IF EXISTS erp_loc_a101;

CREATE TABLE erp_loc_a101 (
cid VARCHAR(50) NOT NULL,
cntry VARCHAR(100), 

last_modified DATETIME NOT NULL DEFAULT NOW() ON UPDATE NOW(), -- Track when record was last changed.
source_system VARCHAR(20) DEFAULT 'ERP', -- Track data origin for lineage

PRIMARY KEY (cid),
INDEX idx_cntry (cntry),
INDEX idx_last_modified (last_modified), -- Essential for incremental loading
INDEX idx_source_system (source_system)
);

-- ERP Customer Table (Simplified)

DROP TABLE IF EXISTS erp_cust_az12;

CREATE TABLE erp_cust_az12 (

cid VARCHAR(50) NOT NULL,
bdate DATE,
gen VARCHAR(20),

-- Simplified change tracking columns
last_modified DATETIME NOT NULL DEFAULT NOW() ON UPDATE NOW(),-- Track when record was last changed
source_system VARCHAR(20) DEFAULT 'ERP', -- Track data origin for lineage

-- Primary key and indexes
PRIMARY KEY (cid),
INDEX idx_bdate (bdate),
INDEX idx_gen (gen),
INDEX idx_last_modified (last_modified), -- Essential for incremental loading
INDEX idx_source_system (source_system)
);

-- ERP Product Category Table (Simplified)

DROP TABLE IF EXISTS erp_px_cat_g1v2;

CREATE TABLE erp_px_cat_g1v2 (
-- Business columns
id VARCHAR(50) NOT NULL,
cat VARCHAR(100),
subcat VARCHAR(100),
maintenance VARCHAR(50),

-- Simplified change tracking columns
last_modified DATETIME NOT NULL DEFAULT NOW() ON UPDATE NOW(), -- Track when record was last changed
source_system VARCHAR(20) DEFAULT 'ERP', -- Track data origin for lineage

-- Primary key and indexes
PRIMARY KEY (id),
INDEX idx_cat (cat),
INDEX idx_subcat (subcat),
INDEX idx_last_modified (last_modified), -- Essential for incremental loading
INDEX idx_source_system (source_system)
);

-- ETL Control Table (Simplified for Date-based Incremental Loading)

DROP TABLE IF EXISTS etl_control;

CREATE TABLE etl_control (
table_name VARCHAR(100) NOT NULL,
last_processed_datetime DATETIME, -- Last processed datetime from source
last_processed_date DATE, -- Last processed date (for daily loads)
last_record_count INT DEFAULT 0,
status VARCHAR(20) DEFAULT 'READY', -- READY, PROCESSING, COMPLETED, ERROR
created_date DATETIME DEFAULT NOW(),
updated_date DATETIME DEFAULT NOW() ON UPDATE NOW(),

PRIMARY KEY (table_name),
INDEX idx_status (status),
INDEX idx_last_processed (last_processed_datetime)
);

-- Initialize control table for simplified incremental loading
INSERT INTO etl_control (table_name, last_processed_datetime, last_processed_date) VALUES
('crm_cust_info', '1900-01-01 00:00:00', '1900-01-01'),
('crm_prd_info', '1900-01-01 00:00:00', '1900-01-01'),
('crm_sales_details', '1900-01-01 00:00:00', '1900-01-01'),
('erp_loc_a101', '1900-01-01 00:00:00', '1900-01-01'),
('erp_cust_az12', '1900-01-01 00:00:00', '1900-01-01'),
('erp_px_cat_g1v2', '1900-01-01 00:00:00', '1900-01-01'),
('dim_customers', '1900-01-01 00:00:00', '1900-01-01'),
('dim_products', '1900-01-01 00:00:00', '1900-01-01'),
('fact_sales', '1900-01-01 00:00:00', '1900-01-01');

-- Simplified Change Log Table (Optional for basic audit trail)
DROP TABLE IF EXISTS change_log;

CREATE TABLE change_log (
log_id BIGINT AUTO_INCREMENT PRIMARY KEY,
table_name VARCHAR(100) NOT NULL,
record_key VARCHAR(100) NOT NULL,
change_type VARCHAR(10) NOT NULL, -- INSERT, UPDATE, DELETE
change_timestamp DATETIME DEFAULT NOW(),
details JSON,

INDEX idx_table_name (table_name),
INDEX idx_record_key (record_key)
);

-- Show Created Objects
SELECT 'Silver Layer Tables Created:' AS message;
SHOW TABLES;