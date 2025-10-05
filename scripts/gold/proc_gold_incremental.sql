USE gold;

DELIMITER //

-- INCREMENTAL GOLD LAYER LOAD PROCEDURE (Daily ETL)

DROP PROCEDURE IF EXISTS load_gold_incremental//

CREATE PROCEDURE load_gold_incremental()
BEGIN

    DECLARE start_time DATETIME;
    DECLARE end_time DATETIME;
    DECLARE batch_start_time DATETIME;
    DECLARE duration_seconds INT;
    DECLARE records_processed INT DEFAULT 0;
    DECLARE total_records INT DEFAULT 0;
    DECLARE v_process_date DATE;
    
    -- Variables for tracking last processed times
    DECLARE v_last_processed_dim_customers DATETIME;
    DECLARE v_last_processed_dim_products DATETIME;
    DECLARE v_last_processed_fact_sales DATETIME;
    -- Removed explicit transaction handling to avoid temp table rollback error 1751
    -- Error handling (must be declared after all variables)
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        -- Restore safe update mode in case of error
        SET SESSION sql_safe_updates = @original_sql_safe_updates;
    
        GET DIAGNOSTICS CONDITION 1
            @sqlstate = RETURNED_SQLSTATE,
            @errno = MYSQL_ERRNO,
            @text = MESSAGE_TEXT;
    
        SELECT 'ERROR OCCURRED DURING INCREMENTAL GOLD LOADING' AS message,
               @errno AS error_number, @sqlstate AS sql_state, @text AS error_message;
    END;
    
    -- Set process date
    SET v_process_date = CURDATE();
    
    -- Temporarily disable safe update mode to allow bulk operations
    SET @original_sql_safe_updates = @@SESSION.sql_safe_updates;
    SET SESSION sql_safe_updates = 0;
    
    -- Update all processing tables to PROCESSING status
    UPDATE silver.etl_control SET
        status = 'PROCESSING',
        updated_date = NOW()
    WHERE table_name IN ('dim_customers', 'dim_products', 'fact_sales');
    
    -- Get last processed timestamps from control table
    SELECT last_processed_datetime INTO v_last_processed_dim_customers
    FROM silver.etl_control WHERE table_name = 'dim_customers';
    
    SELECT last_processed_datetime INTO v_last_processed_dim_products
    FROM silver.etl_control WHERE table_name = 'dim_products';
    
    SELECT last_processed_datetime INTO v_last_processed_fact_sales
    FROM silver.etl_control WHERE table_name = 'fact_sales';
    
    -- No explicit START TRANSACTION (operate in autocommit mode to avoid rollback limitations on temporary tables)
    SET batch_start_time = NOW();
    SELECT CONCAT('Gold Layer Loading for: ', v_process_date) AS message;
    

    -- Process Customer Dimension: SCD Type 2 (Check-Close-Insert Logic)
   
    SET start_time = NOW();
    
    SELECT '>> Processing: dim_customers (SCD Type 2 Check-Close-Insert)' AS message;
    -- select count(*) from dim_customers;
    
    -- Step 1: close existing current records for customers that have changes.
    UPDATE dim_customers d
    SET
        effective_end_date = NOW(),
        is_current = FALSE,
        last_modified = NOW()
    WHERE d.is_current = TRUE
    AND EXISTS (
        SELECT 1 FROM silver.crm_cust_info tc
        LEFT JOIN silver.erp_cust_az12 ca ON tc.cst_key = ca.cid
        LEFT JOIN silver.erp_loc_a101 la ON tc.cst_key = la.cid
        WHERE tc.cst_id = d.customer_id
        AND (tc.last_modified > v_last_processed_dim_customers OR
             ca.last_modified > v_last_processed_dim_customers OR
             la.last_modified > v_last_processed_dim_customers)
        -- Check if any business fields have changed
        AND (
            IFNULL(d.customer_number, '') != IFNULL(tc.cst_key, '') OR
            IFNULL(d.first_name, '') != IFNULL(tc.cst_firstname, '') OR
            IFNULL(d.last_name, '') != IFNULL(tc.cst_lastname, '') OR
            IFNULL(d.country, '') != COALESCE(la.cntry, 'n/a') OR
            IFNULL(d.marital_status, '') != IFNULL(tc.cst_marital_status, '') OR
            IFNULL(d.gender, '') != CASE
                                    WHEN tc.cst_gndr != 'n/a' THEN tc.cst_gndr
                                    ELSE COALESCE(ca.gen, 'n/a')
                                    END OR
            IFNULL(d.birthdate, '1900-01-01') != IFNULL(ca.bdate, '1900-01-01') OR
            IFNULL(d.create_date, '1900-01-01') != IFNULL(tc.cst_create_date, '1900-01-01')
        )
    );
    
    SET @records_closed = ROW_COUNT();
    SELECT CONCAT('Existing customer records closed: ', @records_closed) AS message;
    
    -- Step 2: Insert new customers and new versions of 'changed' customers
    INSERT INTO dim_customers (
        customer_id,
        customer_number,
        first_name,
        last_name,
        country,
        marital_status,
        gender,
        birthdate,
        create_date,
        effective_start_date,
        effective_end_date,
        is_current,
        last_modified,
        source_system
    )
    SELECT
        tc.cst_id,
        tc.cst_key,
        tc.cst_firstname,
        tc.cst_lastname,
        COALESCE(la.cntry, 'n/a') AS country,
        tc.cst_marital_status,
        CASE
            WHEN tc.cst_gndr != 'n/a' THEN tc.cst_gndr
            ELSE COALESCE(ca.gen, 'n/a')
        END AS gender,
        ca.bdate,
        tc.cst_create_date,
        v_process_date as effective_start_date,
        '9999-12-31' as effective_end_date,
        TRUE as is_current,
        NOW() as last_modified,
        'INTEGRATED' as source_system
    FROM silver.crm_cust_info tc
    LEFT JOIN silver.erp_cust_az12 ca ON tc.cst_key = ca.cid
    LEFT JOIN silver.erp_loc_a101 la ON tc.cst_key = la.cid
    WHERE
        -- Only process records modified today (incremental approach)
        (tc.last_modified > v_last_processed_dim_customers OR
         ca.last_modified > v_last_processed_dim_customers OR
         la.last_modified > v_last_processed_dim_customers)
        AND (
            -- Insert for new customers (never existed)
            NOT EXISTS (
                SELECT 1 FROM dim_customers d
                WHERE d.customer_id = tc.cst_id
            )
            OR
            -- Insert for existing customers that just had their current record closed
            EXISTS (
                SELECT 1 FROM dim_customers d
                WHERE d.customer_id = tc.cst_id
                AND d.is_current = FALSE
                AND d.effective_end_date = NOW() -- We use NOW() in the UPDATE, not DATE_SUB
            )
        );
    SET @records_inserted = ROW_COUNT();
    SELECT CONCAT('Customer records inserted: ', @records_inserted) AS message;
    SET records_processed = @records_closed + @records_inserted;
    SET total_records = total_records + records_processed;
    SET end_time = NOW();
    
    SET duration_seconds = TIMESTAMPDIFF (SECOND, start_time, end_time);
    SELECT CONCAT('>> Customers Processed: ', records_processed, ' (', @records_closed, ' closed + ', @records_inserted, ' inserted) | Duration: ', duration_seconds, 'seconds') AS message;
    
    
    -- Process Product Dimension: SCD Type 1 (Upsert Logic)
    
    SET start_time = NOW();
    SELECT '>> Processing: dim_products (SCD Type 1 Upsert)' AS message;
    
    -- Debug: Check if we have any product records to process today
    SELECT COUNT(*) AS products_to_process
    FROM silver.crm_prd_info tp
    WHERE DATE(tp.last_modified) > v_last_processed_dim_products
    AND tp.prd_id IS NOT NULL
    AND tp.prd_key IS NOT NULL;
    
    -- Debug: Check for potential data quality issues
    SELECT 'Data Quality Check: Products with NULL or empty keys' AS debug_message;
    SELECT COUNT(*) AS products_with_null_keys
    FROM silver.crm_prd_info tp
    WHERE DATE(tp.last_modified) > v_last_processed_dim_products
    AND (tp.prd_id IS NULL OR tp.prd_key IS NULL OR tp.prd_key = '');
    
    -- Debug: Check for duplicate product_number that might cause constraint violations
    SELECT 'Data Quality Check: Duplicate product_number in Silver' AS debug_message;
    SELECT tp.prd_key as duplicate_product_key, COUNT(*) as duplicate_count, GROUP_CONCAT(tp.prd_id) as affected_p
    FROM silver.crm_prd_info tp
    WHERE DATE(tp.last_modified) > v_last_processed_dim_products
    AND tp.prd_key IS NOT NULL
    AND tp.prd_key != ''
    GROUP BY tp.prd_key
    HAVING COUNT(*) > 1
    LIMIT 5;
    
    SELECT 'Starting product updates...' AS debug_message;
    
    -- Step 1: Update existing products that have changes (with safer error handling)
    
    -- First, let's check what products exist in Gold that match silver data
    SELECT 'Checking existing products in Gold...' AS debug_message;
    SELECT COUNT(*) AS existing_products_in_gold
    FROM dim_products d
    WHERE EXISTS (
        SELECT 1 FROM silver.crm_prd_info tp
        WHERE tp.prd_id = d.product_id
        AND DATE(tp.last_modified) > v_last_processed_dim_products
        AND tp.prd_id IS NOT NULL
        AND tp.prd_key IS NOT NULL
        AND tp.prd_key != ''
    );
    
    -- Get the count into a variable to check if we need to update
    SELECT COUNT(*) INTO @existing_count
    FROM dim_products d
    WHERE EXISTS (
        SELECT 1 FROM silver.crm_prd_info tp
        WHERE tp.prd_id = d.product_id
        AND DATE(tp.last_modified) > v_last_processed_dim_products
        AND tp.prd_id IS NOT NULL
        AND tp.prd_key IS NOT NULL
        AND tp.prd_key != ''
    );
    
    -- Only do UPDATE if there are existing products to update
    IF @existing_count > 0 THEN
        SELECT 'Updating existing products...' AS debug_message;
    
        UPDATE dim_products d
        INNER JOIN (
            SELECT DISTINCT -- Handle duplicates in Silver
                prd_id,
                prd_key,
                prd_nm,
                cat_id,
                prd_cost,
                prd_line,
                prd_start_dt,
                prd_end_dt
            FROM silver.crm_prd_info tp
            WHERE DATE(tp.last_modified) > v_last_processed_dim_products
            AND tp.prd_id IS NOT NULL
            AND tp.prd_key IS NOT NULL
            AND tp.prd_key != ''
        ) tp ON d.product_id = tp.prd_id
        SET
            d.product_number = COALESCE(tp.prd_key, d.product_number),
            d.product_name = COALESCE(tp.prd_nm, d.product_name, 'Unknown Product'),
            d.category_id = COALESCE(tp.cat_id, d.category_id, 'UNKNOWN'),
            d.category = COALESCE(d.category, 'n/a'), -- Assuming these dimensions are populated elsewhere or are 'n/a' for SCD Type 1
            d.subcategory = COALESCE(d.subcategory, 'n/a'), -- Assuming these dimensions are populated elsewhere or are 'n/a' for SCD Type 1
            d.maintenance = COALESCE(d.maintenance, 'n/a'), -- Assuming these dimensions are populated elsewhere or are 'n/a' for SCD Type 1
            d.cost = COALESCE(tp.prd_cost, d.cost, 0),
            d.product_line = COALESCE(tp.prd_line, d.product_line, 'n/a'),
            d.start_date = COALESCE(tp.prd_start_dt, d.start_date),
            d.is_active = CASE WHEN tp.prd_end_dt IS NULL THEN TRUE ELSE FALSE END,
            d.last_modified = NOW(),
            d.source_system = 'INTEGRATED';
        SET @records_updated = ROW_COUNT();
    ELSE
        SELECT 'No existing products to update, skipping UPDATE...' AS debug_message;
        SET @records_updated = 0;
    END IF;
    
    SELECT CONCAT('Existing product records updated: ', @records_updated) AS message;
    
    -- Step 2: Insert new products (simplified and safer approach)
    SELECT 'Starting product inserts...' AS debug_message;
    
    -- Check how many new products we expect to insert
    SELECT COUNT(DISTINCT tp.prd_id) AS new_products_to_insert
    FROM silver.crm_prd_info tp
    WHERE DATE(tp.last_modified) > v_last_processed_dim_products
    AND tp.prd_id IS NOT NULL
    AND tp.prd_key IS NOT NULL
    AND tp.prd_key != ''
    AND NOT EXISTS (
        SELECT 1 FROM dim_products d WHERE d.product_id = tp.prd_id
    );
    
    -- Simple INSERT with careful duplicate handling
    INSERT IGNORE INTO dim_products (
        product_id,
        product_number,
        product_name,
        category_id,
        category,
        subcategory,
        maintenance,
        cost,
        product_line,
        start_date,
        is_active,
        last_modified,
        source_system
    )
    SELECT DISTINCT
        tp.prd_id,
        tp.prd_key,
        COALESCE(tp.prd_nm, 'Unknown Product'),
        COALESCE(tp.cat_id, 'UNKNOWN'),
        'n/a' AS category,
        'n/a' AS subcategory,
        'n/a' AS maintenance,
        COALESCE(tp.prd_cost, 0),
        COALESCE(tp.prd_line, 'n/a'),
        tp.prd_start_dt,
        CASE WHEN tp.prd_end_dt IS NULL THEN TRUE ELSE FALSE END as is_active,
        NOW() as last_modified,
        'INTEGRATED' as source_system
    FROM silver.crm_prd_info tp
    WHERE DATE(tp.last_modified) > v_last_processed_dim_products
    AND tp.prd_id IS NOT NULL
    AND tp.prd_key IS NOT NULL
    AND tp.prd_key != ''
    AND NOT EXISTS (
        SELECT 1 FROM dim_products d WHERE d.product_id = tp.prd_id
    )
    ORDER BY tp.prd_id;
    
    SET @records_inserted = ROW_COUNT();
    SELECT CONCAT('New product records inserted: ', @records_inserted) AS message;
    
    SET records_processed = @records_updated + @records_inserted;
    SET total_records = total_records + records_processed;
    SET end_time = NOW();
    SET duration_seconds = TIMESTAMPDIFF (SECOND, start_time, end_time);
    
    SELECT CONCAT('>> Products Processed: ', records_processed, ' (', @records_updated, ' updated + ', @records_inserted, ' inserted, took ', duration_seconds, 's)') AS message;
    
    -- (Autocommit) Dimension phase completed; proceeding to fact phase without explicit transaction
    
    
    -- Process Fact_Sales: Check-Then-Insert Logic (Duplicate Prevention)
    
    SET start_time = NOW();
    SELECT '>> Processing: fact_sales (Check-Then-Insert)' AS message;
    
    /* FACT LOAD DIAGNOSTICS & STAGING APPROACH
    Goals:
    1. Avoid silent skips (no INSERT IGNORE masking)
    2. Provide reason counts for exclusion
    3. Fallback to order_date if last_modified filter yields 0
    4. Allow UNKNOWN dimension mapping when desired
    */
    
    -- Ensure UNKNOWN dimension rows exist (once). Use business key -1.
    -- Customers UNKNOWN (only if not already there)
    INSERT INTO dim_customers (
        customer_id, customer_number, first_name, last_name, country, marital_status, gender,
        birthdate, create_date, effective_start_date, effective_end_date, is_current, last_modified, source_system
    )
    SELECT
        -1, 'UNKNOWN', 'UNKNOWN', 'n/a', 'n/a', 'n/a', 'n/a',
        '1900-01-01', '1900-01-01', '1900-01-01', '9999-12-31', TRUE, NOW(), 'SYSTEM'
    WHERE NOT EXISTS (SELECT 1 FROM dim_customers WHERE customer_id = -1 AND is_current = TRUE);
    
    -- Products UNKNOWN
    INSERT INTO dim_products (
        product_id, product_number, product_name, category_id, category, subcategory, maintenance,
        cost, product_line, start_date, is_active, last_modified, source_system
    )
    SELECT
        -1, 'UNKNOWN PRODUCT', 'UNKNOWN PRODUCT', 'UNKNOWN', 'n/a', 'n/a', 'n/a',
        0, 'n/a', '1900-01-01', TRUE, NOW(), 'SYSTEM'
    WHERE NOT EXISTS (SELECT 1 FROM dim_products WHERE product_id = -1);
    
    
    -- Get UNKNOWN surrogate keys
    SELECT customer_surrogate_key INTO @unk_customer_sk FROM dim_customers WHERE customer_id = -1 AND is_current = TRUE LIMIT 1;
    SELECT product_surrogate_key INTO @unk_product_sk FROM dim_products WHERE product_id = -1 LIMIT 1;
    
    
    -- Diagnostic counts (Raw Sales)
    SELECT COUNT(*) INTO @sales_last_mod FROM silver.crm_sales_details sd WHERE sd.last_modified > v_last_processed_fact_sales;
    SELECT COUNT(*) INTO @sales_order_date FROM silver.crm_sales_details sd WHERE sd.sls_order_dt > v_last_processed_fact_sales;
    
    -- Determine filter mode
    SET @use_order_date := IF(@sales_last_mod = 0 AND @sales_order_date > 0, 1, 0);
    SELECT CASE WHEN @use_order_date=1 THEN 'Using order_date filter (fallback)' ELSE 'Using last_modified filter' END AS fact_filter_strategy;

    -- Direct insert into fact_sales with all logic combined
    -- Ensure UNKNOWN surrogate keys exist
    SELECT customer_surrogate_key INTO @unk_customer_sk 
    FROM dim_customers 
    WHERE customer_id = -1 AND is_current = TRUE 
    LIMIT 1;

    SELECT product_surrogate_key INTO @unk_product_sk 
    FROM dim_products 
    WHERE product_id = -1 
    LIMIT 1;

    -- Insert into fact_sales (incremental load with duplicate prevention)
    INSERT INTO fact_sales (
        customer_surrogate_key,
        product_surrogate_key,
        order_number,
        customer_id,
        product_number,
        order_date,
        shipping_date,
        due_date,
        sales_amount,
        quantity,
        price,
        last_modified
    )
    SELECT
        COALESCE(dc.customer_surrogate_key, @unk_customer_sk) AS customer_surrogate_key,
        COALESCE(dp.product_surrogate_key, @unk_product_sk) AS product_surrogate_key,
        sd.sls_ord_num,
        sd.sls_cust_id,
        sd.sls_prd_key,
        sd.sls_order_dt,
        sd.sls_ship_dt,
        sd.sls_due_dt,
        sd.sls_sales,
        sd.sls_quantity,
        sd.sls_price,
        NOW() AS last_modified
    FROM silver.crm_sales_details sd
    LEFT JOIN dim_customers dc 
        ON dc.customer_id = sd.sls_cust_id 
        AND dc.is_current = TRUE
    LEFT JOIN dim_products dp 
        ON dp.product_number = sd.sls_prd_key 
        AND dp.is_active = TRUE
    WHERE
    (
        (@use_order_date = 0 AND DATE(sd.last_modified) > DATE(v_last_processed_fact_sales))
        OR
        (@use_order_date = 1 AND DATE(sd.sls_order_dt) > DATE(v_last_processed_fact_sales))
    )
    AND sd.sls_quantity > 0
    AND sd.sls_price >= 0
    AND sd.sls_sales >= 0
    AND NOT EXISTS (
        SELECT 1 
        FROM fact_sales f
        WHERE f.order_number = sd.sls_ord_num
          AND f.customer_id = sd.sls_cust_id
          AND f.product_number = sd.sls_prd_key
    );


    SET @records_inserted = ROW_COUNT();
    SELECT CONCAT('Sales Fact Records inserted: ', @records_inserted) AS message;
    
    -- Updating etl_control for dim_customer, dim_product, fact_sales
    CALL silver.update_etl_control_status('dim_customers, dim_products, fact_sales', 'COMPLETED');

    -- Post-insert diagnostics
    SELECT COUNT(*) INTO @unknown_facts
    FROM fact_sales f
    JOIN dim_customers c ON f.customer_surrogate_key = c.customer_surrogate_key
    JOIN dim_products p ON f.product_surrogate_key = p.product_surrogate_key
    WHERE (c.customer_id = -1 OR p.product_id = -1)
    AND f.last_modified >= DATE_SUB(NOW(), INTERVAL 1 HOUR);
    
    IF @unknown_facts > 0 THEN
        SELECT CONCAT('NOTICE: ', @unknown_facts, ' facts used UNKNOWN dimension members') AS warning_message;
    END IF;
    
    SET records_processed = @records_inserted;
    SET total_records = total_records + records_processed;
    
    SET end_time = NOW();
    SET duration_seconds = TIMESTAMPDIFF(SECOND, start_time, end_time);
    SELECT CONCAT('>> Sales Facts Processed: ', records_processed, ' | Duration: ', duration_seconds, ' seconds') AS message;
    
    -- Data Quality validation
    SELECT '>> Performing Data Quality checks...' AS message;
    -- Use existing Gold views for data quality checks
    SELECT * FROM vw_referential_integrity;
    
    -- (Autocommit) No final COMMIT needed
    
    SET duration_seconds = TIMESTAMPDIFF(SECOND, batch_start_time, NOW());
    
    SELECT 'Gold Layer Load Completed Successfully' AS message;
    SELECT CONCAT(' - Total Records Processed: ', total_records) AS message;
    SELECT CONCAT(' - Total Duration: ', duration_seconds, ' seconds') AS message;
    SELECT CONCAT(' - Process Date: ', v_process_date) AS message;
    
    -- Final record counts using Gold Views
    SELECT * FROM vw_gold_data_quality;
    
    -- Restore original safe update mode setting
    SET SESSION sql_safe_updates = @original_sql_safe_updates;

END//
DELIMITER ;