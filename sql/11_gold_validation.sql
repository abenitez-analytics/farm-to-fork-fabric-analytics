/* ============================================================
   Taylor Farms Portfolio Project
   11 — Gold validation gate for the pipeline
   RUN IN THE WAREHOUSE (SQL query editor). Synthetic data.

   WHAT IT DOES
   dbo.usp_validate_gold runs integrity checks that do NOT depend on
   hard-coded totals (so they keep working when data changes):
     1  no shipment lost between FactShipment and FactShipmentEnriched
     2  LotGenealogy has one row per enriched shipment
     3  no NULL cold chain status / freshness / lot in the enriched fact
     4  every status is Compliant, Breach or No Data
     5  dimension keys are UNIQUE (our NOT ENFORCED keys will not stop duplicates)
     6  every shipment date key exists in DimDate (no orphans)
   If ANY check fails the procedure raises an error with a message that lists
   what failed, so the pipeline activity (and the pipeline) FAILS.
   If everything is fine it returns one row: 'Gold validation passed'.
   HOW TO RUN: select the whole CREATE OR ALTER block and run it once (STEP 1),
   then run the EXEC line alone (STEP 2). The editor has no GO separator.
   ============================================================ */

/* STEP 1 */
CREATE OR ALTER PROCEDURE dbo.usp_validate_gold
AS
BEGIN
    DECLARE @msg NVARCHAR(2000) = N'';   -- collects one sentence per failed check
    DECLARE @n   BIGINT;                 -- scratch number reused by every check

    -- 1) Rows lost (or duplicated) between FactShipment and FactShipmentEnriched. Expected 0.
    SELECT @n = (SELECT COUNT(*) FROM dbo.FactShipment) - (SELECT COUNT(*) FROM dbo.FactShipmentEnriched);
    IF @n <> 0
        SET @msg = @msg + N'Enriched fact differs from FactShipment by ' + CAST(@n AS NVARCHAR(20)) + N' rows; ';

    -- 2) LotGenealogy must have one row per enriched shipment. Expected 0.
    SELECT @n = (SELECT COUNT(*) FROM dbo.FactShipmentEnriched) - (SELECT COUNT(*) FROM dbo.LotGenealogy);
    IF @n <> 0
        SET @msg = @msg + N'LotGenealogy differs from the enriched fact by ' + CAST(@n AS NVARCHAR(20)) + N' rows; ';

    -- 3) NULLs where Silver data should have arrived. Expected 0.
    SELECT @n = COUNT(*)
    FROM dbo.FactShipmentEnriched
    WHERE ColdChainStatus IS NULL OR FreshnessAtDelivery IS NULL OR LotKey IS NULL;
    IF @n <> 0
        SET @msg = @msg + CAST(@n AS NVARCHAR(20)) + N' enriched shipments have a NULL status, freshness or lot; ';

    -- 4) Only the three known statuses may exist. Expected 0.
    SELECT @n = COUNT(*)
    FROM dbo.FactShipmentEnriched
    WHERE ColdChainStatus NOT IN ('Compliant', 'Breach', 'No Data');
    IF @n <> 0
        SET @msg = @msg + CAST(@n AS NVARCHAR(20)) + N' shipments have an unknown cold chain status; ';

    -- 5) Duplicate dimension keys (rows minus distinct keys). Expected 0 for each.
    SELECT @n = COUNT(*) - COUNT(DISTINCT DateKey)     FROM dbo.DimDate;
    IF @n <> 0 SET @msg = @msg + N'DimDate has ' + CAST(@n AS NVARCHAR(20)) + N' duplicate keys; ';

    SELECT @n = COUNT(*) - COUNT(DISTINCT FarmKey)     FROM dbo.DimFarm;
    IF @n <> 0 SET @msg = @msg + N'DimFarm has ' + CAST(@n AS NVARCHAR(20)) + N' duplicate keys; ';

    SELECT @n = COUNT(*) - COUNT(DISTINCT ProductKey)  FROM dbo.DimProduct;
    IF @n <> 0 SET @msg = @msg + N'DimProduct has ' + CAST(@n AS NVARCHAR(20)) + N' duplicate keys; ';

    SELECT @n = COUNT(*) - COUNT(DISTINCT DCKey)       FROM dbo.DimDistributionCenter;
    IF @n <> 0 SET @msg = @msg + N'DimDistributionCenter has ' + CAST(@n AS NVARCHAR(20)) + N' duplicate keys; ';

    SELECT @n = COUNT(*) - COUNT(DISTINCT CustomerKey) FROM dbo.DimCustomer;
    IF @n <> 0 SET @msg = @msg + N'DimCustomer has ' + CAST(@n AS NVARCHAR(20)) + N' duplicate keys; ';

    SELECT @n = COUNT(*) - COUNT(DISTINCT TruckKey)    FROM dbo.DimTruck;
    IF @n <> 0 SET @msg = @msg + N'DimTruck has ' + CAST(@n AS NVARCHAR(20)) + N' duplicate keys; ';

    -- 6) Orphans: shipment delivery dates that DimDate does not contain. Expected 0.
    SELECT @n = COUNT(*)
    FROM dbo.FactShipmentEnriched AS s
    LEFT JOIN dbo.DimDate AS d ON d.DateKey = s.DeliveryDateKey
    WHERE d.DateKey IS NULL;
    IF @n <> 0
        SET @msg = @msg + CAST(@n AS NVARCHAR(20)) + N' shipments have a delivery date missing from DimDate; ';

    -- Verdict: THROW stops the procedure with an error. The statement before it ends with ';'.
    IF LEN(@msg) > 0
    BEGIN
        THROW 50001, @msg, 1;
    END;

    SELECT 'Gold validation passed' AS Result;
END;

/* STEP 2 — run this line ALONE, after the procedure exists.
   Expected: one row, 'Gold validation passed'. */
EXEC dbo.usp_validate_gold;
