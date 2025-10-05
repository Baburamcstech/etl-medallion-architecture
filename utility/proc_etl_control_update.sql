USE silver;

DELIMITER //

-- ETL CONTROL UPDATE PROCEDURE
-- ============================
DROP PROCEDURE IF EXISTS update_etl_control_status//

CREATE PROCEDURE update_etl_control_status(
    IN p_table_names TEXT,
    IN p_status VARCHAR(20)
)
BEGIN
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        SELECT CONCAT('ERROR: Failed to update ETL control status for tables: ', p_table_names) AS error_message;
    END;

    UPDATE silver.etl_control
    SET last_processed_date = DATE(NOW()),
        last_processed_datetime = NOW(),
        status = p_status,
        updated_date = NOW()
    WHERE FIND_IN_SET(table_name, p_table_names) > 0;

END//

DELIMITER ;