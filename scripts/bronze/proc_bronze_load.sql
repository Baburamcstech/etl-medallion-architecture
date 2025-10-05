/*
Stored Procedure: Load Bronze Layer (Source -> Bronze) MySQL Version

Script Purpose:
This stored procedure loads data into the bronze tables from external CSV files.
It performs the following actions:
- Truncates the bronze tables before loading data.
- Uses LOAD DATA INFILE to load data from CSV files to bronze tables.

Parameters:
None.
This stored procedure does not accept any parameters or return any values.

Usage Example:
CALL load_bronze();
*/

USE bronze;

DELIMITER //
DROP PROCEDURE IF EXISTS load_bronze//

CREATE PROCEDURE load_bronze()

BEGIN
    DECLARE start_time DATETIME;
    DECLARE end_time DATETIME;
    DECLARE batch_start_time DATETIME;
    DECLARE batch_end_time DATETIME;
    DECLARE duration_seconds INT;

    -- Error handling
    DECLARE CONTINUE HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        GET DIAGNOSTICS CONDITION 1
        @sqlstate = RETURNED_SQLSTATE,
        @errno = MYSQL_ERRNO,
        @text = MESSAGE_TEXT;

        SELECT 'ERROR OCCURRED DURING BRONZE LOADING' AS message,
           @errno AS error_number, @sqlstate AS sql_state, @text AS error_message;
    END;

    SET batch_start_time = NOW();

    -- Temporarily disable foreign key checks for truncation/load operations
    SET FOREIGN_KEY_CHECKS = 0;

    SELECT 'Starting Bronze Layer Full Load' AS message;
    SELECT '----------------------' AS message;

    -- Load CRM Customer Info
    SET start_time = NOW();
    SELECT '>> Truncating Table: crm_cust_info' AS message;
    TRUNCATE TABLE crm_cust_info;

    SELECT '>> Inserting Data Into: crm_cust_info' AS message;

    LOAD DATA INFILE '/var/lib/mysql-files/cust_info.csv'
    INTO TABLE crm_cust_info
    FIELDS TERMINATED BY ','
    LINES TERMINATED BY '\n'
    IGNORE 1 ROWS
    (@cst_id, @cst_key, @cst_firstname, @cst_lastname, @cst_marital_status, @cst_gndr, @cst_create_date, @last_modified)
    SET
        cst_id          = CASE 
                              WHEN TRIM(@cst_id) REGEXP '^-?[0-9]+$' THEN @cst_id
                              ELSE NULL
                          END,
        cst_key         = NULLIF(TRIM(@cst_key), ''),
        cst_firstname   = NULLIF(TRIM(@cst_firstname), ''),
        cst_lastname    = NULLIF(TRIM(@cst_lastname), ''),
        cst_marital_status = NULLIF(TRIM(@cst_marital_status), ''),
        cst_gndr        = NULLIF(TRIM(@cst_gndr), ''),
        cst_create_date = CASE 
                              WHEN TRIM(@cst_create_date) REGEXP '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' 
                              THEN STR_TO_DATE(TRIM(@cst_create_date), '%Y-%m-%d')
                              ELSE NULL
                          END,
        last_modified   = NOW();

         --- above line
        SET end_time = NOW();
        SET duration_seconds = TIMESTAMPDIFF(SECOND, start_time, end_time);
    SELECT CONCAT('>> Load Duration: ', duration_seconds, ' seconds') AS message;

    -- Load CRM Product Info
    SET start_time = NOW();
    SELECT '>> Truncating Table: crm_prd_info' AS message;
    TRUNCATE TABLE crm_prd_info;

    SELECT '>> Inserting Data Into: crm_prd_info' AS message;


    LOAD DATA INFILE '/var/lib/mysql-files/prd_info.csv'
    INTO TABLE crm_prd_info
    FIELDS TERMINATED BY ','
    LINES TERMINATED BY '\n'
    IGNORE 1 ROWS
    (prd_id, prd_key, prd_nm, @temp_cost, prd_line, @temp_start_dt, @temp_end_dt)
    SET 
        prd_cost = CASE 
                      WHEN TRIM(@temp_cost) REGEXP '^[0-9]+(\\.[0-9]+)?$' 
                           THEN @temp_cost
                      ELSE NULL 
                   END,
        prd_start_dt = CASE 
                          WHEN TRIM(@temp_start_dt) REGEXP '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
                          THEN STR_TO_DATE(TRIM(@temp_start_dt), '%Y-%m-%d')
                          ELSE NULL
                       END,
        prd_end_dt = CASE 
                        WHEN TRIM(@temp_end_dt) REGEXP '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
                        THEN STR_TO_DATE(TRIM(@temp_end_dt), '%Y-%m-%d')
                        ELSE NULL
                     END,
        last_modified = NOW();



    SET end_time = NOW();
    SET duration_seconds = TIMESTAMPDIFF(SECOND, start_time, end_time);
    SELECT CONCAT('>> Load Duration: ', duration_seconds, ' seconds') AS message;

    -- Load CRM Sales Details
    SET start_time = NOW();
    SELECT '>> Truncating Table: crm_sales_details' AS message;
    TRUNCATE TABLE crm_sales_details;

    SELECT '>> Inserting Data Into: crm_sales_details' AS message;

    LOAD DATA INFILE '/var/lib/mysql-files/sales_details.csv'
    INTO TABLE crm_sales_details
    FIELDS TERMINATED BY ','
    LINES TERMINATED BY '\n'
    IGNORE 1 ROWS
    (sls_ord_num, sls_prd_key, @sls_cust_id, @sls_order_dt, @sls_ship_dt, @sls_due_dt, @sls_sales, @sls_quantity, @sls_price, @last_modified)
    SET
        sls_cust_id   = CASE WHEN TRIM(@sls_cust_id) REGEXP '^-?[0-9]+$' THEN @sls_cust_id ELSE NULL END,
        sls_order_dt  = CASE WHEN TRIM(@sls_order_dt) REGEXP '^-?[0-9]+$' THEN @sls_order_dt ELSE NULL END,
        sls_ship_dt   = CASE WHEN TRIM(@sls_ship_dt) REGEXP '^-?[0-9]+$' THEN @sls_ship_dt ELSE NULL END,
        sls_due_dt    = CASE WHEN TRIM(@sls_due_dt) REGEXP '^-?[0-9]+$' THEN @sls_due_dt ELSE NULL END,
        sls_sales     = CASE WHEN TRIM(@sls_sales) REGEXP '^-?[0-9]+$' THEN @sls_sales ELSE NULL END,
        sls_quantity  = CASE WHEN TRIM(@sls_quantity) REGEXP '^-?[0-9]+$' THEN @sls_quantity ELSE NULL END,
        sls_price     = CASE WHEN TRIM(@sls_price) REGEXP '^-?[0-9]+$' THEN @sls_price ELSE NULL END,
        last_modified = NOW();


    SET end_time = NOW();
    SET duration_seconds = TIMESTAMPDIFF(SECOND, start_time, end_time);
    SELECT CONCAT('>> Load Duration: ', duration_seconds, ' seconds') AS message;

    -- Load ERP Location Data
    SET start_time = NOW();
    SELECT '>> Truncating Table: erp_loc_a101' AS message;
    TRUNCATE TABLE erp_loc_a101;

    SELECT '>> Inserting Data Into: erp_loc_a101' AS message;

    LOAD DATA INFILE '/var/lib/mysql-files/loc_a101.csv'
    INTO TABLE erp_loc_a101
    FIELDS TERMINATED BY ','
    LINES TERMINATED BY '\n'
    IGNORE 1 ROWS
    (@cid, @cntry, @last_modified)
    SET
        cid           = NULLIF(TRIM(@cid), ''),
        cntry         = NULLIF(TRIM(@cntry), ''),
        last_modified = NOW();


    SET end_time = NOW();
    SET duration_seconds = TIMESTAMPDIFF(SECOND, start_time, end_time);
    SELECT CONCAT('>> Load Duration: ', duration_seconds, ' seconds') AS message;

    -- Load ERP Customer Data
    SET start_time = NOW();
    SELECT '>> Truncating Table: erp_cust_az12' AS message;
    TRUNCATE TABLE erp_cust_az12;

    SELECT '>> Inserting Data Into: erp_cust_az12' AS message;

    LOAD DATA INFILE '/var/lib/mysql-files/cust_az12.csv'
    INTO TABLE erp_cust_az12
    FIELDS TERMINATED BY ','
    LINES TERMINATED BY '\n'
    IGNORE 1 ROWS
    (@cid, @bdate, @gen, @last_modified)
    SET
        cid           = NULLIF(TRIM(@cid), ''),
        bdate         = CASE 
                            WHEN TRIM(@bdate) REGEXP '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' 
                            THEN STR_TO_DATE(TRIM(@bdate), '%Y-%m-%d')
                            ELSE NULL
                        END,
        gen           = NULLIF(TRIM(@gen), ''),
        last_modified = NOW();


    SET end_time = NOW();
    SET duration_seconds = TIMESTAMPDIFF(SECOND, start_time, end_time);
    SELECT CONCAT('>> Load Duration: ', duration_seconds, ' seconds') AS message;

    -- Load ERP Product Category Data
    SET start_time = NOW();
    SELECT '>> Truncating Table: erp_px_cat_g1v2' AS message;
    TRUNCATE TABLE erp_px_cat_g1v2;

    SELECT '>> Inserting Data Into: erp_px_cat_g1v2' AS message;
    LOAD DATA INFILE '/var/lib/mysql-files/px_cat_g1v2.csv'
    INTO TABLE erp_px_cat_g1v2
    FIELDS TERMINATED BY ','
    LINES TERMINATED BY '\n'
    IGNORE 1 ROWS
    (@id, @cat, @subcat, @maintenance, @last_modified)
    SET
        id           = NULLIF(TRIM(@id), ''),
        cat          = NULLIF(TRIM(@cat), ''),
        subcat       = NULLIF(TRIM(@subcat), ''),
        maintenance  = NULLIF(TRIM(@maintenance), ''),
        last_modified = NOW();


    SET end_time = NOW();
    SET duration_seconds = TIMESTAMPDIFF(SECOND, start_time, end_time);
    SELECT CONCAT('>> Load Duration: ', duration_seconds, ' seconds') AS message;

    -- Finalize and Report
    SET FOREIGN_KEY_CHECKS = 1;
    SELECT '----------------------' AS message;
    SET batch_end_time = NOW();
    SET duration_seconds = TIMESTAMPDIFF(SECOND, batch_start_time, batch_end_time);
    SELECT 'Bronze Layer Full Load Completed Successfully' AS message;
    SELECT CONCAT('Total ETL Duration: ', duration_seconds, ' seconds') AS message;

END//
DELIMITER ;

