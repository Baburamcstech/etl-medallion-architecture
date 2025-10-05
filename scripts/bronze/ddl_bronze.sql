/*
DDL Script: Create Bronze Tables MySQL Version

Script Purpose:
This script creates tables in the 'bronze' database, dropping existing tables
if they already exist.
Run this script to re-define the DDL structure of 'bronze' Tables

MySQL Differences from SQL Server:
- No GO statements
- Different syntax for checking table existence
- NVARCHAR becomes VARCHAR
- Different data types and syntax
*/

-- Use the bronze database
USE bronze;

-- Drop and create bronze tables
DROP TABLE IF EXISTS crm_cust_info;

CREATE TABLE crm_cust_info (
cst_id INT,
cst_key VARCHAR(50),
cst_firstname VARCHAR(50),
cst_lastname VARCHAR(50),
cst_marital_status VARCHAR(50),
cst_gndr VARCHAR(50),
cst_create_date DATE,
last_modified DATETIME,

INDEX idx_last_modified (last_modified)
);

DROP TABLE IF EXISTS crm_prd_info;

CREATE TABLE crm_prd_info (
prd_id INT,
cat_id VARCHAR(50),
prd_key VARCHAR(50),
prd_nm VARCHAR(100),
prd_cost INT,
prd_line VARCHAR(50),
prd_start_dt DATE,
prd_end_dt DATE,
last_modified DATETIME,

INDEX idx_last_modified (last_modified)
);

DROP TABLE IF EXISTS crm_sales_details;

CREATE TABLE crm_sales_details (
sls_ord_num VARCHAR(50),
sls_prd_key VARCHAR(50),
sls_cust_id INT,
sls_order_dt INT,
sls_ship_dt INT,
sls_due_dt INT,
sls_sales INT,
sls_quantity INT,
sls_price INT,
last_modified DATETIME,

INDEX idx_last_modified (last_modified)
);

DROP TABLE IF EXISTS erp_loc_a101;

CREATE TABLE erp_loc_a101 (
cid VARCHAR(50),
cntry VARCHAR(50),
last_modified DATETIME,

INDEX idx_last_modified (last_modified)
);

DROP TABLE IF EXISTS erp_cust_az12;

CREATE TABLE erp_cust_az12 (
cid VARCHAR(50),
bdate DATE,
gen VARCHAR(20),
last_modified DATETIME,

INDEX idx_last_modified (last_modified)
);

DROP TABLE IF EXISTS erp_px_cat_g1v2;

CREATE TABLE erp_px_cat_g1v2 (
id VARCHAR(50),
cat VARCHAR(50),
subcat VARCHAR(50),
maintenance VARCHAR(50),
last_modified DATETIME,

INDEX idx_last_modified (last_modified)
);

-- Show created objects
SELECT 'Bronze Layer Tables Created:' AS message;
SHOW TABLES;