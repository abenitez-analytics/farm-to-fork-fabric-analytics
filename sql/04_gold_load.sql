/* ============================================================
   Taylor Farms Portfolio Project
   04 — Gold load: bring the Silver tables into the Warehouse
   ============================================================
   RUN THIS IN THE WAREHOUSE (SQL query editor), NOT in the Lakehouse.

   WHY SQL INSIDE THE WAREHOUSE (and not another Copy job)?
   A Warehouse can read Lakehouse tables in the same workspace directly,
   using a three-part name: lakehouse.schema.table. So we can build Gold
   tables with CREATE TABLE ... AS SELECT (CTAS):
     - no Copy job per table, and no DECIMAL-vs-FLOAT type fights like the
       one we hit earlier (CTAS takes the types from the query);
     - joins to the existing Warehouse tables happen in the same statement;
     - we wrap it in a stored procedure, so a pipeline can run it later
       with one activity.

   WHAT IT CREATES
     dbo.FactShipmentEnriched  one row per shipment: the original keys and
                               quantities PLUS cold chain result (from
                               sensors) and freshness at delivery. This
                               becomes the shipment fact in Power BI.
     dbo.LotGenealogy          the flat farm-to-fork trace table with
                               readable names (farm, product, customer, DC).
                               Ideal for the Data Agent and for recall
                               questions in plain English.

   NOT LOADED, ON PURPOSE: silver.sales_waste. dbo.FactSales already holds
   every column needed, and Waste % will be a DAX measure (that is the
   point of the DAX part of the project).

   BEFORE YOU RUN: the Lakehouse SQL endpoint can take a minute or two to
   notice tables that a notebook just wrote. If STEP 1 says the table is not
   found, wait a minute and retry (or refresh the Lakehouse in the workspace).
   ============================================================ */


/* ------------------------------------------------------------
   STEP 1 — Can the Warehouse see the Silver tables?
   Run each SELECT alone. Expect rows back (5,965 shipments).
   ------------------------------------------------------------ */
SELECT TOP 5 * FROM fresh_lakehouse.silver.lot_genealogy;
SELECT TOP 5 * FROM fresh_lakehouse.silver.shipment_cold_chain;
SELECT TOP 5 * FROM fresh_lakehouse.silver.shipment_freshness;


/* ------------------------------------------------------------
   STEP 2 — The refresh procedure
   Drop-and-rebuild keeps it simple and safe to re-run (idempotent).
   Select the whole CREATE OR ALTER PROCEDURE block and run it once.
   ------------------------------------------------------------ */
CREATE OR ALTER PROCEDURE dbo.usp_refresh_gold
AS
BEGIN

    /* ---- Table 1: FactShipmentEnriched ----------------------------
       Start from the Warehouse's own FactShipment (it owns the keys that
       the dimensions join to) and LEFT JOIN the Silver results by
       ShipmentKey. LEFT JOIN means a shipment is never lost if a Silver
       row is missing; it would show up as NULLs we can test for.
       The extra joins to batch and lot add LotKey, ProductKey and FarmKey,
       so Power BI can slice shipments by product and farm directly. */
    DROP TABLE IF EXISTS dbo.FactShipmentEnriched;

    CREATE TABLE dbo.FactShipmentEnriched
    AS
    SELECT
        s.ShipmentKey,
        s.ShipmentID,
        s.BatchKey,
        b.LotKey,
        b.ProductKey,
        l.FarmKey,
        s.DCKey,
        s.TruckKey,
        s.CustomerKey,
        s.ShipDateKey,
        s.DeliveryDateKey,
        s.QuantityShippedUnits,

        -- Cold chain, recomputed from the sensor readings (notebook 02)
        cc.ComputedStatus                              AS ColdChainStatus,   -- Compliant / Breach / No Data
        CASE cc.ComputedStatus
             WHEN 'Compliant' THEN CAST(1 AS BIT)
             WHEN 'Breach'    THEN CAST(0 AS BIT)
             ELSE NULL                                  -- No Data is neither pass nor fail
        END                                            AS IsColdChainCompliant,
        cc.ReadingCount,
        cc.LowestTempF,
        cc.PeakTempF,
        cc.OutOfRangeReadings,
        cc.FirstBreachTime,

        -- Freshness at delivery (notebook 03)
        fr.DaysHarvestToDelivery,
        fr.DaysRemainingAtDelivery,
        fr.FreshnessAtDelivery,
        CAST(fr.FreshnessBand AS VARCHAR(20))          AS FreshnessBand
    FROM dbo.FactShipment AS s
    LEFT JOIN dbo.FactProductionBatch AS b
           ON b.BatchKey = s.BatchKey
    LEFT JOIN dbo.FactHarvestLot AS l
           ON l.LotKey = b.LotKey
    LEFT JOIN fresh_lakehouse.silver.shipment_cold_chain AS cc
           ON cc.ShipmentKey = s.ShipmentKey
    LEFT JOIN fresh_lakehouse.silver.shipment_freshness AS fr
           ON fr.ShipmentKey = s.ShipmentKey;


    /* ---- Table 2: LotGenealogy ------------------------------------
       The flat trace table from notebook 01. Lakehouse text columns arrive
       as very wide VARCHAR(8000); we CAST them to sensible sizes so the
       Gold table is tidy and BI tools get clean metadata. */
    DROP TABLE IF EXISTS dbo.LotGenealogy;

    CREATE TABLE dbo.LotGenealogy
    AS
    SELECT
        g.LotKey,
        CAST(g.LotID            AS VARCHAR(20))  AS LotID,
        CAST(g.FarmID           AS VARCHAR(20))  AS FarmID,
        CAST(g.FarmName         AS VARCHAR(100)) AS FarmName,
        CAST(g.FarmRegion       AS VARCHAR(50))  AS FarmRegion,
        CAST(g.FarmCountry      AS VARCHAR(50))  AS FarmCountry,
        CAST(g.GrowingMethod    AS VARCHAR(20))  AS GrowingMethod,
        CAST(g.ProductID        AS VARCHAR(20))  AS ProductID,
        CAST(g.ProductName      AS VARCHAR(100)) AS ProductName,
        CAST(g.ProductCategory  AS VARCHAR(50))  AS ProductCategory,
        g.ShelfLifeDays,
        g.HarvestDate,
        g.QuantityHarvestedLbs,
        g.BatchKey,
        CAST(g.BatchID          AS VARCHAR(20))  AS BatchID,
        g.ProductionDate,
        g.QuantityProducedUnits,
        g.ShipmentKey,
        CAST(g.ShipmentID       AS VARCHAR(20))  AS ShipmentID,
        g.ShipDate,
        g.DeliveryDate,
        g.QuantityShippedUnits,
        g.ColdChainCompliant,
        CAST(g.TruckID          AS VARCHAR(20))  AS TruckID,
        CAST(g.DCID             AS VARCHAR(20))  AS DCID,
        CAST(g.DCName           AS VARCHAR(100)) AS DCName,
        CAST(g.DCCity           AS VARCHAR(50))  AS DCCity,
        CAST(g.CustomerID       AS VARCHAR(20))  AS CustomerID,
        CAST(g.CustomerName     AS VARCHAR(100)) AS CustomerName,
        CAST(g.ChannelType      AS VARCHAR(20))  AS ChannelType,
        g.DaysHarvestToDelivery
    FROM fresh_lakehouse.silver.lot_genealogy AS g;

END;


/* ------------------------------------------------------------
   STEP 3 — Run it
   ------------------------------------------------------------ */
EXEC dbo.usp_refresh_gold;


/* ------------------------------------------------------------
   STEP 4 — Verify (run each alone and compare with the expected value)
   ------------------------------------------------------------ */

-- 4a) Row counts. Expected: 5,965 and 5,965.
SELECT 'FactShipmentEnriched' AS TableName, COUNT(*) AS Rows FROM dbo.FactShipmentEnriched
UNION ALL
SELECT 'LotGenealogy',          COUNT(*)                      FROM dbo.LotGenealogy;

-- 4b) No shipment lost its Silver data. Expected: all three counts = 0.
SELECT
    SUM(CASE WHEN ColdChainStatus     IS NULL THEN 1 ELSE 0 END) AS MissingColdChain,
    SUM(CASE WHEN FreshnessAtDelivery IS NULL THEN 1 ELSE 0 END) AS MissingFreshness,
    SUM(CASE WHEN LotKey              IS NULL THEN 1 ELSE 0 END) AS MissingLot
FROM dbo.FactShipmentEnriched;

-- 4c) Cold chain results. Expected: Compliant 5,705 / Breach 260 (4.4% breach).
SELECT ColdChainStatus,
       COUNT(*) AS Shipments,
       CAST(100.0 * COUNT(*) / SUM(COUNT(*)) OVER () AS DECIMAL(5,2)) AS Pct
FROM dbo.FactShipmentEnriched
GROUP BY ColdChainStatus;

-- 4d) Freshness bands. Expected: Excellent 3,128 / Good 2,266 / Fair 571.
SELECT FreshnessBand, COUNT(*) AS Shipments
FROM dbo.FactShipmentEnriched
GROUP BY FreshnessBand
ORDER BY Shipments DESC;

-- 4e) The recall trace in SQL: the lot from notebook 01. Expected: 3 rows,
--     4,326 units in total.
SELECT LotID, FarmName, ProductName, ShipmentID, DeliveryDate,
       CustomerName, DCName, QuantityShippedUnits
FROM dbo.LotGenealogy
WHERE LotID = 'LOT-000354'
ORDER BY DeliveryDate;
