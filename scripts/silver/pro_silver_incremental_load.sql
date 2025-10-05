/*
Stored Procedure: Incremental Silver Layer Load (Bronze -> Silver)
 Script Purpose:
 This stored procedure performs incremental ETL to populate Silver
 from Bronze tables using last_modified timestamps and etl_control tables
 Key Features:
 - Uses last_modified column from Bronze tables for change detection
 - Tracks progress in etl_control table with last_processed_datetime tracking
 - Performs UPSERT operations (INSERT ON DUPLICATE KEY UPDATE)
 - Handles data type conversions and basic data quality checks
 - Atomic transaction with error handling
 Parameters:
 None - automatically determines incremental load based on etl_control
 Usage Examples:
 CALL load_silver_incremental();
 */
USE silver;
DELIMITER //

-- INCREMENTAL SILVER LAYER LOAD PROCEDURE
DROP PROCEDURE IF EXISTS load_silver_incremental//

CREATE PROCEDURE load_silver_incremental()
BEGIN
    DECLARE v_start_time DATETIME;
    DECLARE v_end_time DATETIME;
    DECLARE v_duration_seconds INT;
    DECLARE v_total_records INT DEFAULT 0;
    DECLARE v_table_records INT;

    -- Variables for tracking last processed times
    DECLARE v_last_processed_crm_cust DATETIME;
    DECLARE v_last_processed_crm_prd DATETIME;
    DECLARE v_last_processed_crm_sales DATETIME;
    DECLARE v_last_processed_erp_loc DATETIME;
    DECLARE v_last_processed_erp_cust DATETIME;
    DECLARE v_last_processed_erp_cat DATETIME;

    -- Error handling
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
     BEGIN
        ROLLBACK;
        GET DIAGNOSTICS CONDITION 1
        @sqlstate = RETURNED_SQLSTATE,
        @errno = MYSQL_ERRNO,
        @text = MESSAGE_TEXT;

        -- Update status to ERROR in control table
        UPDATE etl_control SET
            status = 'ERROR',
            updated_date = NOW()
        WHERE status = 'PROCESSING';

        SELECT 'ERROR OCCURRED DURING SILVER INCREMENTAL LOADING' AS message,
        @errno AS error_number, @sqlstate AS sql_state, @text AS error_message;
    END;

    SET v_start_time = NOW();

    START TRANSACTION;

    -- Update all processing tables to PROCESSING status
    SELECT 'Starting Silver Layer Incremental Load' AS message;
    SELECT '----------------------' AS message;

    UPDATE etl_control SET
        status = 'PROCESSING',
        updated_date = NOW()
    WHERE table_name IN ('crm_cust_info', 'crm_prd_info', 'crm_sales_details',
                         'erp_loc_a101', 'erp_cust_az12', 'erp_px_cat_g1v2');


    -- Get last processed timestamps from control table
    SELECT last_processed_datetime INTO v_last_processed_crm_cust
    FROM etl_control WHERE table_name = 'crm_cust_info';

    SELECT last_processed_datetime INTO v_last_processed_crm_prd
    FROM etl_control WHERE table_name = 'crm_prd_info';

    SELECT last_processed_datetime INTO v_last_processed_crm_sales
    FROM etl_control WHERE table_name = 'crm_sales_details';

    SELECT last_processed_datetime INTO v_last_processed_erp_loc
    FROM etl_control WHERE table_name = 'erp_loc_a101';

    SELECT last_processed_datetime INTO v_last_processed_erp_cust
    FROM etl_control WHERE table_name = 'erp_cust_az12';

    SELECT last_processed_datetime INTO v_last_processed_erp_cat
    FROM etl_control WHERE table_name = 'erp_px_cat_g1v2';

    -- Load CRM Customer Info (Incremental with deduplication)
    SELECT '>> Processing: crm_cust_info (incremental)' AS message;

    INSERT INTO crm_cust_info (
        cst_id, cst_key, cst_firstname, cst_lastname,
        cst_marital_status, cst_gndr, cst_create_date,
        last_modified, source_system
    )
    SELECT DISTINCT
        b.cst_id,
        b.cst_key,
        TRIM(b.cst_firstname) AS cst_firstname,
        TRIM(b.cst_lastname) AS cst_lastname,
        CASE
            WHEN UPPER(b.cst_marital_status) IN ('S', 'SINGLE') THEN 'Single'
            WHEN UPPER(b.cst_marital_status) IN ('M', 'MARRIED') THEN 'Married'
            WHEN UPPER(b.cst_marital_status) IN ('D', 'DIVORCED') THEN 'Divorced'
            WHEN UPPER(b.cst_marital_status) IN ('W', 'WIDOWED') THEN 'Widowed'
            ELSE COALESCE(b.cst_marital_status, 'Unknown')
        END AS cst_marital_status,
        CASE
            WHEN UPPER(b.cst_gndr) IN ('M', 'MALE') THEN 'Male'
            WHEN UPPER(b.cst_gndr) IN ('F', 'FEMALE') THEN 'Female'
            ELSE COALESCE(b.cst_gndr, 'n/a')
        END AS cst_gndr,
        b.cst_create_date,
        NOW() AS last_modified,
        'CRM' AS source_system
    FROM bronze.crm_cust_info b
    WHERE b.last_modified > v_last_processed_crm_cust
    AND b.cst_id IS NOT NULL
    AND b.cst_key IS NOT NULL
    ON DUPLICATE KEY UPDATE
        cst_key = VALUES(cst_key),
        cst_firstname = VALUES(cst_firstname),
        cst_lastname = VALUES(cst_lastname),
        cst_marital_status = VALUES(cst_marital_status),
        cst_gndr = VALUES(cst_gndr),
        cst_create_date = VALUES(cst_create_date),
        last_modified = NOW();

    SET v_table_records = ROW_COUNT();
    SET v_total_records = v_total_records + v_table_records;

    -- Update control table
    UPDATE etl_control SET
        last_processed_datetime = (SELECT MAX(last_modified) FROM bronze.crm_cust_info),
        last_processed_date = CURDATE(),
        last_record_count = v_table_records,
        status = 'COMPLETED',
        updated_date = NOW()
    WHERE table_name = 'crm_cust_info';
    SELECT CONCAT('Customer records processed: ', v_table_records) AS message;

    -- Load CRM Product Info (Incremental)
    SELECT '>> Processing: crm_prd_info (incremental)' AS message;
    INSERT INTO crm_prd_info (
        prd_id, cat_id, prd_key, prd_nm, prd_cost,
        prd_line, prd_start_dt, prd_end_dt,
        last_modified, source_system
    )
    SELECT DISTINCT
        b.prd_id,
        SUBSTRING(b.prd_key, 1, 2) AS cat_id,
        b.prd_key,
        COALESCE(b.prd_nm, 'Unknown Product') AS prd_nm,
        CASE
            WHEN b.prd_cost IS NULL OR b.prd_cost <= 0 THEN 0.00
            ELSE CAST(b.prd_cost AS DECIMAL(10,2))
        END AS prd_cost,
        CASE
            WHEN b.prd_key LIKE 'A%' THEN 'Product Line A'
            WHEN b.prd_key LIKE 'B%' THEN 'Product Line B'
            WHEN b.prd_key LIKE 'C%' THEN 'Product Line C'
            ELSE COALESCE(b.prd_line, 'Standard')
        END AS prd_line,
        CASE
            WHEN b.prd_start_dt IS NULL THEN NULL
            ELSE DATE(b.prd_start_dt)
        END AS prd_start_dt,
        CASE
            WHEN b.prd_end_dt IS NULL THEN NULL
            ELSE DATE(b.prd_end_dt)
        END AS prd_end_dt,
        NOW() AS last_modified,
        'CRM' AS source_system
    FROM bronze.crm_prd_info b
    WHERE b.last_modified > v_last_processed_crm_prd
    AND b.prd_id IS NOT NULL
    AND b.prd_key IS NOT NULL
    ON DUPLICATE KEY UPDATE
        cat_id = VALUES(cat_id),
        prd_key = VALUES (prd_key),
        prd_nm = VALUES(prd_nm),
        prd_cost = VALUES (prd_cost),
        prd_line = VALUES(prd_line),
        prd_start_dt = VALUES(prd_start_dt),
        prd_end_dt = VALUES(prd_end_dt),
        last_modified = NOW();

    SET v_table_records = ROW_COUNT();
    SET v_total_records = v_total_records + v_table_records;

    -- Update control table
    UPDATE etl_control SET
        last_processed_datetime = (SELECT MAX(last_modified) FROM bronze.crm_prd_info),
        last_processed_date = CURDATE(),
        last_record_count = v_table_records,
        status = 'COMPLETED',
        updated_date = NOW()
    WHERE table_name = 'crm_prd_info';
    SELECT CONCAT('Product records processed: ', v_table_records) AS message;

    -- Load CRM Sales Details (Incremental with data type conversion)
    SELECT '>> Processing: crm_sales_details (incremental)' AS message;
    INSERT INTO crm_sales_details (
        sls_ord_num, sls_prd_key, sls_cust_id, sls_order_dt,
        sls_ship_dt, sls_due_dt, sls_sales, sls_quantity, sls_price,
        last_modified, source_system
    )
    SELECT DISTINCT
        b.sls_ord_num,
        b.sls_prd_key,
        b.sls_cust_id,
        -- Convert INT dates (YYYYMMDD) to proper DATE
        CASE
            WHEN b.sls_order_dt IS NULL OR b.sls_order_dt = 0 THEN NULL
            WHEN LENGTH(CAST(b.sls_order_dt AS CHAR)) = 8 THEN
                STR_TO_DATE(CAST(b.sls_order_dt AS CHAR), '%Y%m%d')
            ELSE NULL
        END AS sls_order_dt,
        CASE
            WHEN b.sls_ship_dt IS NULL OR b.sls_ship_dt = 0 THEN NULL
            WHEN LENGTH(CAST(b.sls_ship_dt AS CHAR)) = 8 THEN
                STR_TO_DATE(CAST(b.sls_ship_dt AS CHAR), '%Y%m%d')
            ELSE NULL
        END AS sls_ship_dt,
        CASE
            WHEN b.sls_due_dt IS NULL OR b.sls_due_dt = 0 THEN NULL
            WHEN LENGTH(CAST(b.sls_due_dt AS CHAR)) = 8 THEN
                STR_TO_DATE(CAST(b.sls_due_dt AS CHAR), '%Y%m%d')
            ELSE NULL
        END AS sls_due_dt,
        -- Convert INT currency to DECIMAL
        CASE
            WHEN b.sls_sales IS NULL THEN 0.00
            ELSE CAST(b.sls_sales AS DECIMAL(12,2))
        END AS sls_sales,
        COALESCE(b.sls_quantity, 0) AS sls_quantity,
        CASE
            WHEN b.sls_price IS NULL THEN 0.00
            ELSE CAST(b.sls_price AS DECIMAL(10,2))
        END AS sls_price,
        NOW() AS last_modified,
        'CRM' AS source_system
    FROM bronze.crm_sales_details b
    WHERE b.last_modified > v_last_processed_crm_sales
    AND b.sls_ord_num IS NOT NULL
    AND b.sls_prd_key IS NOT NULL
    AND b.sls_cust_id IS NOT NULL
    ON DUPLICATE KEY UPDATE
        sls_cust_id = VALUES(sls_cust_id),
        sls_order_dt = VALUES(sls_order_dt),
        sls_ship_dt = VALUES(sls_ship_dt),
        sls_due_dt = VALUES(sls_due_dt),
        sls_sales = VALUES(sls_sales),
        sls_quantity = VALUES(sls_quantity),
        sls_price = VALUES(sls_price),
        last_modified = NOW();

    SET v_table_records = ROW_COUNT();
    SET v_total_records = v_total_records + v_table_records;

    -- Update control table
    UPDATE etl_control
    SET
        last_processed_datetime = (SELECT MAX(last_modified) FROM bronze.crm_sales_details),
        last_processed_date = CURDATE(),
        last_record_count = v_table_records,
        status = 'COMPLETED',
        updated_date = NOW()
    WHERE table_name = 'crm_sales_details';

    SELECT CONCAT('Sales records processed: ', v_table_records) AS message;

    -- Load ERP Location Data (Incremental)
    SELECT '>> Processing: erp_loc_a101 (incremental)' AS message;

    INSERT INTO erp_loc_a101 (
        cid, cntry, last_modified, source_system
    )
    SELECT DISTINCT
        b.cid,
        COALESCE (TRIM(b.cntry), 'Unknown') AS cntry,
        NOW() AS last_modified,
        'ERP' AS source_system
    FROM bronze.erp_loc_a101 b
    WHERE b.last_modified > v_last_processed_erp_loc
    AND b.cid IS NOT NULL
    ON DUPLICATE KEY UPDATE
        cntry = VALUES(cntry),
        last_modified = NOW();

    SET v_table_records = ROW_COUNT();
    SET v_total_records = v_total_records + v_table_records;

    -- Update control table
    UPDATE etl_control SET
        last_processed_datetime = (SELECT MAX(last_modified) FROM bronze.erp_loc_a101),
        last_processed_date = CURDATE(),
        last_record_count = v_table_records,
        status = 'COMPLETED',
        updated_date = NOW()
    WHERE table_name = 'erp_loc_a101';
    SELECT CONCAT('ERP Location records processed: ', v_table_records) AS message;

    -- Load ERP Customer Data (Incremental)
    SELECT '>> Processing: erp_cust_az12 (incremental)' AS message;

    INSERT INTO erp_cust_az12 (
        cid, bdate, gen, last_modified, source_system
    )
    SELECT DISTINCT
        b.cid,
        b.bdate,
        CASE
            WHEN UPPER(b.gen) IN ('M', 'MALE') THEN 'Male'
            WHEN UPPER(b.gen) IN ('F', 'FEMALE') THEN 'Female'
            ELSE COALESCE(b.gen, 'n/a')
        END AS gen,
        NOW() AS last_modified,
        'ERP' AS source_system
    FROM bronze.erp_cust_az12 b
    WHERE b.last_modified > v_last_processed_erp_cust
    AND b.cid IS NOT NULL
    ON DUPLICATE KEY UPDATE
        bdate = VALUES(bdate),
        gen = VALUES(gen),
        last_modified = NOW();

    SET v_table_records = ROW_COUNT();
    SET v_total_records = v_total_records + v_table_records;

    -- Update control table
    UPDATE etl_control SET
        last_processed_datetime = (SELECT MAX(last_modified) FROM bronze.erp_cust_az12),
        last_processed_date = CURDATE(),
        last_record_count = v_table_records,
        status = 'COMPLETED',
        updated_date = NOW()
    WHERE table_name = 'erp_cust_az12';

    SELECT CONCAT('ERP Customer records processed: ', v_table_records) AS message;

    -- Load ERP Product Category Data (Incremental)
    SELECT '>> Processing: erp_px_cat_g1v2 (incremental)' AS message;

    INSERT INTO erp_px_cat_g1v2 (
        id, cat, subcat, maintenance, last_modified, source_system
    )
    SELECT DISTINCT
        b.id,
        COALESCE(TRIM(b.cat), 'Unknown') AS cat,
        COALESCE(TRIM(b.subcat), 'Unknown') AS subcat,
        COALESCE(TRIM(b.maintenance), 'Standard') AS maintenance,
        NOW() AS last_modified,
        'ERP' AS source_system
    FROM bronze.erp_px_cat_g1v2 b
    WHERE b.last_modified > v_last_processed_erp_cat
    AND b.id IS NOT NULL
    ON DUPLICATE KEY UPDATE
        cat = VALUES(cat),
        subcat = VALUES(subcat),
        maintenance = VALUES(maintenance),
        last_modified = NOW();

    SET v_table_records = ROW_COUNT();
    SET v_total_records = v_total_records + v_table_records;

    -- Update control table
    UPDATE etl_control SET
        last_processed_datetime = (SELECT MAX(last_modified) FROM bronze.erp_px_cat_g1v2),
        last_processed_date = CURDATE(),
        last_record_count = v_table_records,
        status = 'COMPLETED',
        updated_date = NOW()
    WHERE table_name = 'erp_px_cat_g1v2';

    SELECT CONCAT('ERP Category records processed: ', v_table_records) AS message;

    -- Finalize and Report
    SELECT '----------------------' AS message;

    COMMIT;

    SET v_end_time = NOW();
    SET v_duration_seconds = TIMESTAMPDIFF(SECOND, v_start_time, v_end_time);

    SELECT 'Silver Layer Incremental load completed' AS message;
    SELECT CONCAT(' - Total Records Processed: ', v_total_records) AS message;
    SELECT CONCAT(' - Total Duration: ', v_duration_seconds, ' seconds') AS message;

    -- Show final control table status
    SELECT 'ETL Control Table Status:' AS message;
    SELECT table_name, last_processed_datetime, last_record_count, status, updated_date
    FROM etl_control
    WHERE table_name IN ('crm_cust_info', 'crm_prd_info', 'crm_sales_details',
                         'erp_loc_a101', 'erp_cust_az12', 'erp_px_cat_g1v2')
    ORDER BY table_name;

    -- Show Data Quality Summary
    SELECT 'Data Quality Summary:' AS message;

END//
DELIMITER ;