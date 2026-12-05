/* ============================================================
   Taylor Farms Portfolio Project
   05 — Power BI model prep: close the date gap + audit every relationship
   ============================================================
   RUN THIS IN THE WAREHOUSE (SQL query editor). Run each PART on its own.

   THE PROBLEM THIS FIXES
   dbo.DimDate ends on 2025-12-31, but production, shipping, delivery,
   sensor readings and quality events all happen days AFTER harvest, so
   some fact rows carry dates up to 2026-01-07. In Power BI those rows
   would fall into a "(Blank)" date and silently disappear from date
   visuals. The Warehouse never complained because our foreign keys are
   NOT ENFORCED (they are metadata only), so the audit in PART 3 is the
   control that actually checks them.

   (generate_taylor_farms_data.py has been patched to build the same
   longer DimDate, so regenerating the data gives the same result.)
   ============================================================ */


/* ------------------------------------------------------------
   PART 1 — BEFORE: how many relationships have orphan rows?
   Expected BEFORE the fix: the date relationships show orphans
   (deliveries 10, ship dates 6, sensor readings 31, quality events 2).
   Everything else should already be 0.
   ------------------------------------------------------------ */
SELECT 'FactShipmentEnriched.DeliveryDateKey -> DimDate.DateKey' AS Relationship, COUNT(*) AS OrphanRows
FROM dbo.FactShipmentEnriched AS f LEFT JOIN dbo.DimDate AS d ON d.DateKey = f.DeliveryDateKey
WHERE d.DateKey IS NULL
UNION ALL
SELECT 'FactShipmentEnriched.ShipDateKey -> DimDate.DateKey' AS Relationship, COUNT(*) AS OrphanRows
FROM dbo.FactShipmentEnriched AS f LEFT JOIN dbo.DimDate AS d ON d.DateKey = f.ShipDateKey
WHERE d.DateKey IS NULL
UNION ALL
SELECT 'FactShipmentEnriched.FarmKey -> DimFarm.FarmKey' AS Relationship, COUNT(*) AS OrphanRows
FROM dbo.FactShipmentEnriched AS f LEFT JOIN dbo.DimFarm AS d ON d.FarmKey = f.FarmKey
WHERE d.FarmKey IS NULL
UNION ALL
SELECT 'FactShipmentEnriched.ProductKey -> DimProduct.ProductKey' AS Relationship, COUNT(*) AS OrphanRows
FROM dbo.FactShipmentEnriched AS f LEFT JOIN dbo.DimProduct AS d ON d.ProductKey = f.ProductKey
WHERE d.ProductKey IS NULL
UNION ALL
SELECT 'FactShipmentEnriched.DCKey -> DimDistributionCenter.DCKey' AS Relationship, COUNT(*) AS OrphanRows
FROM dbo.FactShipmentEnriched AS f LEFT JOIN dbo.DimDistributionCenter AS d ON d.DCKey = f.DCKey
WHERE d.DCKey IS NULL
UNION ALL
SELECT 'FactShipmentEnriched.CustomerKey -> DimCustomer.CustomerKey' AS Relationship, COUNT(*) AS OrphanRows
FROM dbo.FactShipmentEnriched AS f LEFT JOIN dbo.DimCustomer AS d ON d.CustomerKey = f.CustomerKey
WHERE d.CustomerKey IS NULL
UNION ALL
SELECT 'FactShipmentEnriched.TruckKey -> DimTruck.TruckKey' AS Relationship, COUNT(*) AS OrphanRows
FROM dbo.FactShipmentEnriched AS f LEFT JOIN dbo.DimTruck AS d ON d.TruckKey = f.TruckKey
WHERE d.TruckKey IS NULL
UNION ALL
SELECT 'FactSensorReading.ShipmentKey -> FactShipmentEnriched.ShipmentKey' AS Relationship, COUNT(*) AS OrphanRows
FROM dbo.FactSensorReading AS f LEFT JOIN dbo.FactShipmentEnriched AS d ON d.ShipmentKey = f.ShipmentKey
WHERE d.ShipmentKey IS NULL
UNION ALL
SELECT 'FactSensorReading.ReadingDateKey -> DimDate.DateKey' AS Relationship, COUNT(*) AS OrphanRows
FROM dbo.FactSensorReading AS f LEFT JOIN dbo.DimDate AS d ON d.DateKey = f.ReadingDateKey
WHERE d.DateKey IS NULL
UNION ALL
SELECT 'FactQualityEvent.LotKey -> FactHarvestLot.LotKey' AS Relationship, COUNT(*) AS OrphanRows
FROM dbo.FactQualityEvent AS f LEFT JOIN dbo.FactHarvestLot AS d ON d.LotKey = f.LotKey
WHERE d.LotKey IS NULL
UNION ALL
SELECT 'FactQualityEvent.EventDateKey -> DimDate.DateKey' AS Relationship, COUNT(*) AS OrphanRows
FROM dbo.FactQualityEvent AS f LEFT JOIN dbo.DimDate AS d ON d.DateKey = f.EventDateKey
WHERE d.DateKey IS NULL
UNION ALL
SELECT 'FactHarvestLot.FarmKey -> DimFarm.FarmKey' AS Relationship, COUNT(*) AS OrphanRows
FROM dbo.FactHarvestLot AS f LEFT JOIN dbo.DimFarm AS d ON d.FarmKey = f.FarmKey
WHERE d.FarmKey IS NULL
UNION ALL
SELECT 'FactHarvestLot.ProductKey -> DimProduct.ProductKey' AS Relationship, COUNT(*) AS OrphanRows
FROM dbo.FactHarvestLot AS f LEFT JOIN dbo.DimProduct AS d ON d.ProductKey = f.ProductKey
WHERE d.ProductKey IS NULL
UNION ALL
SELECT 'FactHarvestLot.HarvestDateKey -> DimDate.DateKey' AS Relationship, COUNT(*) AS OrphanRows
FROM dbo.FactHarvestLot AS f LEFT JOIN dbo.DimDate AS d ON d.DateKey = f.HarvestDateKey
WHERE d.DateKey IS NULL
UNION ALL
SELECT 'FactSales.CustomerKey -> DimCustomer.CustomerKey' AS Relationship, COUNT(*) AS OrphanRows
FROM dbo.FactSales AS f LEFT JOIN dbo.DimCustomer AS d ON d.CustomerKey = f.CustomerKey
WHERE d.CustomerKey IS NULL
UNION ALL
SELECT 'FactSales.ProductKey -> DimProduct.ProductKey' AS Relationship, COUNT(*) AS OrphanRows
FROM dbo.FactSales AS f LEFT JOIN dbo.DimProduct AS d ON d.ProductKey = f.ProductKey
WHERE d.ProductKey IS NULL
UNION ALL
SELECT 'FactSales.DateKey -> DimDate.DateKey' AS Relationship, COUNT(*) AS OrphanRows
FROM dbo.FactSales AS f LEFT JOIN dbo.DimDate AS d ON d.DateKey = f.DateKey
WHERE d.DateKey IS NULL
ORDER BY OrphanRows DESC, Relationship;


/* ------------------------------------------------------------
   PART 2 — Extend DimDate: 2026-01-01 to 2026-03-31 (90 days)
   DELETE first, then INSERT, so the script is safe to run twice
   (no duplicate dates). Columns follow the same rules as the original:
   DayOfWeek 1 = Monday ... 7 = Sunday, Week = ISO week number.
   ------------------------------------------------------------ */
DELETE FROM dbo.DimDate WHERE DateKey >= 20260101;

INSERT INTO dbo.DimDate (DateKey, [Date], [Year], Quarter, [Month], MonthName, Week, DayOfWeek, IsWeekend)
VALUES
    (20260101, '2026-01-01', 2026, 1, 1, 'January', 1, 4, 0),
    (20260102, '2026-01-02', 2026, 1, 1, 'January', 1, 5, 0),
    (20260103, '2026-01-03', 2026, 1, 1, 'January', 1, 6, 1),
    (20260104, '2026-01-04', 2026, 1, 1, 'January', 1, 7, 1),
    (20260105, '2026-01-05', 2026, 1, 1, 'January', 2, 1, 0),
    (20260106, '2026-01-06', 2026, 1, 1, 'January', 2, 2, 0),
    (20260107, '2026-01-07', 2026, 1, 1, 'January', 2, 3, 0),
    (20260108, '2026-01-08', 2026, 1, 1, 'January', 2, 4, 0),
    (20260109, '2026-01-09', 2026, 1, 1, 'January', 2, 5, 0),
    (20260110, '2026-01-10', 2026, 1, 1, 'January', 2, 6, 1),
    (20260111, '2026-01-11', 2026, 1, 1, 'January', 2, 7, 1),
    (20260112, '2026-01-12', 2026, 1, 1, 'January', 3, 1, 0),
    (20260113, '2026-01-13', 2026, 1, 1, 'January', 3, 2, 0),
    (20260114, '2026-01-14', 2026, 1, 1, 'January', 3, 3, 0),
    (20260115, '2026-01-15', 2026, 1, 1, 'January', 3, 4, 0),
    (20260116, '2026-01-16', 2026, 1, 1, 'January', 3, 5, 0),
    (20260117, '2026-01-17', 2026, 1, 1, 'January', 3, 6, 1),
    (20260118, '2026-01-18', 2026, 1, 1, 'January', 3, 7, 1),
    (20260119, '2026-01-19', 2026, 1, 1, 'January', 4, 1, 0),
    (20260120, '2026-01-20', 2026, 1, 1, 'January', 4, 2, 0),
    (20260121, '2026-01-21', 2026, 1, 1, 'January', 4, 3, 0),
    (20260122, '2026-01-22', 2026, 1, 1, 'January', 4, 4, 0),
    (20260123, '2026-01-23', 2026, 1, 1, 'January', 4, 5, 0),
    (20260124, '2026-01-24', 2026, 1, 1, 'January', 4, 6, 1),
    (20260125, '2026-01-25', 2026, 1, 1, 'January', 4, 7, 1),
    (20260126, '2026-01-26', 2026, 1, 1, 'January', 5, 1, 0),
    (20260127, '2026-01-27', 2026, 1, 1, 'January', 5, 2, 0),
    (20260128, '2026-01-28', 2026, 1, 1, 'January', 5, 3, 0),
    (20260129, '2026-01-29', 2026, 1, 1, 'January', 5, 4, 0),
    (20260130, '2026-01-30', 2026, 1, 1, 'January', 5, 5, 0),
    (20260131, '2026-01-31', 2026, 1, 1, 'January', 5, 6, 1),
    (20260201, '2026-02-01', 2026, 1, 2, 'February', 5, 7, 1),
    (20260202, '2026-02-02', 2026, 1, 2, 'February', 6, 1, 0),
    (20260203, '2026-02-03', 2026, 1, 2, 'February', 6, 2, 0),
    (20260204, '2026-02-04', 2026, 1, 2, 'February', 6, 3, 0),
    (20260205, '2026-02-05', 2026, 1, 2, 'February', 6, 4, 0),
    (20260206, '2026-02-06', 2026, 1, 2, 'February', 6, 5, 0),
    (20260207, '2026-02-07', 2026, 1, 2, 'February', 6, 6, 1),
    (20260208, '2026-02-08', 2026, 1, 2, 'February', 6, 7, 1),
    (20260209, '2026-02-09', 2026, 1, 2, 'February', 7, 1, 0),
    (20260210, '2026-02-10', 2026, 1, 2, 'February', 7, 2, 0),
    (20260211, '2026-02-11', 2026, 1, 2, 'February', 7, 3, 0),
    (20260212, '2026-02-12', 2026, 1, 2, 'February', 7, 4, 0),
    (20260213, '2026-02-13', 2026, 1, 2, 'February', 7, 5, 0),
    (20260214, '2026-02-14', 2026, 1, 2, 'February', 7, 6, 1),
    (20260215, '2026-02-15', 2026, 1, 2, 'February', 7, 7, 1),
    (20260216, '2026-02-16', 2026, 1, 2, 'February', 8, 1, 0),
    (20260217, '2026-02-17', 2026, 1, 2, 'February', 8, 2, 0),
    (20260218, '2026-02-18', 2026, 1, 2, 'February', 8, 3, 0),
    (20260219, '2026-02-19', 2026, 1, 2, 'February', 8, 4, 0),
    (20260220, '2026-02-20', 2026, 1, 2, 'February', 8, 5, 0),
    (20260221, '2026-02-21', 2026, 1, 2, 'February', 8, 6, 1),
    (20260222, '2026-02-22', 2026, 1, 2, 'February', 8, 7, 1),
    (20260223, '2026-02-23', 2026, 1, 2, 'February', 9, 1, 0),
    (20260224, '2026-02-24', 2026, 1, 2, 'February', 9, 2, 0),
    (20260225, '2026-02-25', 2026, 1, 2, 'February', 9, 3, 0),
    (20260226, '2026-02-26', 2026, 1, 2, 'February', 9, 4, 0),
    (20260227, '2026-02-27', 2026, 1, 2, 'February', 9, 5, 0),
    (20260228, '2026-02-28', 2026, 1, 2, 'February', 9, 6, 1),
    (20260301, '2026-03-01', 2026, 1, 3, 'March', 9, 7, 1),
    (20260302, '2026-03-02', 2026, 1, 3, 'March', 10, 1, 0),
    (20260303, '2026-03-03', 2026, 1, 3, 'March', 10, 2, 0),
    (20260304, '2026-03-04', 2026, 1, 3, 'March', 10, 3, 0),
    (20260305, '2026-03-05', 2026, 1, 3, 'March', 10, 4, 0),
    (20260306, '2026-03-06', 2026, 1, 3, 'March', 10, 5, 0),
    (20260307, '2026-03-07', 2026, 1, 3, 'March', 10, 6, 1),
    (20260308, '2026-03-08', 2026, 1, 3, 'March', 10, 7, 1),
    (20260309, '2026-03-09', 2026, 1, 3, 'March', 11, 1, 0),
    (20260310, '2026-03-10', 2026, 1, 3, 'March', 11, 2, 0),
    (20260311, '2026-03-11', 2026, 1, 3, 'March', 11, 3, 0),
    (20260312, '2026-03-12', 2026, 1, 3, 'March', 11, 4, 0),
    (20260313, '2026-03-13', 2026, 1, 3, 'March', 11, 5, 0),
    (20260314, '2026-03-14', 2026, 1, 3, 'March', 11, 6, 1),
    (20260315, '2026-03-15', 2026, 1, 3, 'March', 11, 7, 1),
    (20260316, '2026-03-16', 2026, 1, 3, 'March', 12, 1, 0),
    (20260317, '2026-03-17', 2026, 1, 3, 'March', 12, 2, 0),
    (20260318, '2026-03-18', 2026, 1, 3, 'March', 12, 3, 0),
    (20260319, '2026-03-19', 2026, 1, 3, 'March', 12, 4, 0),
    (20260320, '2026-03-20', 2026, 1, 3, 'March', 12, 5, 0),
    (20260321, '2026-03-21', 2026, 1, 3, 'March', 12, 6, 1),
    (20260322, '2026-03-22', 2026, 1, 3, 'March', 12, 7, 1),
    (20260323, '2026-03-23', 2026, 1, 3, 'March', 13, 1, 0),
    (20260324, '2026-03-24', 2026, 1, 3, 'March', 13, 2, 0),
    (20260325, '2026-03-25', 2026, 1, 3, 'March', 13, 3, 0),
    (20260326, '2026-03-26', 2026, 1, 3, 'March', 13, 4, 0),
    (20260327, '2026-03-27', 2026, 1, 3, 'March', 13, 5, 0),
    (20260328, '2026-03-28', 2026, 1, 3, 'March', 13, 6, 1),
    (20260329, '2026-03-29', 2026, 1, 3, 'March', 13, 7, 1),
    (20260330, '2026-03-30', 2026, 1, 3, 'March', 14, 1, 0),
    (20260331, '2026-03-31', 2026, 1, 3, 'March', 14, 2, 0);

-- Expected: 821 rows, last date 2026-03-31
SELECT COUNT(*) AS DimDateRows, MIN([Date]) AS FirstDate, MAX([Date]) AS LastDate FROM dbo.DimDate;


/* ------------------------------------------------------------
   PART 3 — AFTER: run the same audit again. Expected: OrphanRows = 0
   on every line. Keep this query: run it after every data refresh.
   ------------------------------------------------------------ */
SELECT 'FactShipmentEnriched.DeliveryDateKey -> DimDate.DateKey' AS Relationship, COUNT(*) AS OrphanRows
FROM dbo.FactShipmentEnriched AS f LEFT JOIN dbo.DimDate AS d ON d.DateKey = f.DeliveryDateKey
WHERE d.DateKey IS NULL
UNION ALL
SELECT 'FactShipmentEnriched.ShipDateKey -> DimDate.DateKey' AS Relationship, COUNT(*) AS OrphanRows
FROM dbo.FactShipmentEnriched AS f LEFT JOIN dbo.DimDate AS d ON d.DateKey = f.ShipDateKey
WHERE d.DateKey IS NULL
UNION ALL
SELECT 'FactShipmentEnriched.FarmKey -> DimFarm.FarmKey' AS Relationship, COUNT(*) AS OrphanRows
FROM dbo.FactShipmentEnriched AS f LEFT JOIN dbo.DimFarm AS d ON d.FarmKey = f.FarmKey
WHERE d.FarmKey IS NULL
UNION ALL
SELECT 'FactShipmentEnriched.ProductKey -> DimProduct.ProductKey' AS Relationship, COUNT(*) AS OrphanRows
FROM dbo.FactShipmentEnriched AS f LEFT JOIN dbo.DimProduct AS d ON d.ProductKey = f.ProductKey
WHERE d.ProductKey IS NULL
UNION ALL
SELECT 'FactShipmentEnriched.DCKey -> DimDistributionCenter.DCKey' AS Relationship, COUNT(*) AS OrphanRows
FROM dbo.FactShipmentEnriched AS f LEFT JOIN dbo.DimDistributionCenter AS d ON d.DCKey = f.DCKey
WHERE d.DCKey IS NULL
UNION ALL
SELECT 'FactShipmentEnriched.CustomerKey -> DimCustomer.CustomerKey' AS Relationship, COUNT(*) AS OrphanRows
FROM dbo.FactShipmentEnriched AS f LEFT JOIN dbo.DimCustomer AS d ON d.CustomerKey = f.CustomerKey
WHERE d.CustomerKey IS NULL
UNION ALL
SELECT 'FactShipmentEnriched.TruckKey -> DimTruck.TruckKey' AS Relationship, COUNT(*) AS OrphanRows
FROM dbo.FactShipmentEnriched AS f LEFT JOIN dbo.DimTruck AS d ON d.TruckKey = f.TruckKey
WHERE d.TruckKey IS NULL
UNION ALL
SELECT 'FactSensorReading.ShipmentKey -> FactShipmentEnriched.ShipmentKey' AS Relationship, COUNT(*) AS OrphanRows
FROM dbo.FactSensorReading AS f LEFT JOIN dbo.FactShipmentEnriched AS d ON d.ShipmentKey = f.ShipmentKey
WHERE d.ShipmentKey IS NULL
UNION ALL
SELECT 'FactSensorReading.ReadingDateKey -> DimDate.DateKey' AS Relationship, COUNT(*) AS OrphanRows
FROM dbo.FactSensorReading AS f LEFT JOIN dbo.DimDate AS d ON d.DateKey = f.ReadingDateKey
WHERE d.DateKey IS NULL
UNION ALL
SELECT 'FactQualityEvent.LotKey -> FactHarvestLot.LotKey' AS Relationship, COUNT(*) AS OrphanRows
FROM dbo.FactQualityEvent AS f LEFT JOIN dbo.FactHarvestLot AS d ON d.LotKey = f.LotKey
WHERE d.LotKey IS NULL
UNION ALL
SELECT 'FactQualityEvent.EventDateKey -> DimDate.DateKey' AS Relationship, COUNT(*) AS OrphanRows
FROM dbo.FactQualityEvent AS f LEFT JOIN dbo.DimDate AS d ON d.DateKey = f.EventDateKey
WHERE d.DateKey IS NULL
UNION ALL
SELECT 'FactHarvestLot.FarmKey -> DimFarm.FarmKey' AS Relationship, COUNT(*) AS OrphanRows
FROM dbo.FactHarvestLot AS f LEFT JOIN dbo.DimFarm AS d ON d.FarmKey = f.FarmKey
WHERE d.FarmKey IS NULL
UNION ALL
SELECT 'FactHarvestLot.ProductKey -> DimProduct.ProductKey' AS Relationship, COUNT(*) AS OrphanRows
FROM dbo.FactHarvestLot AS f LEFT JOIN dbo.DimProduct AS d ON d.ProductKey = f.ProductKey
WHERE d.ProductKey IS NULL
UNION ALL
SELECT 'FactHarvestLot.HarvestDateKey -> DimDate.DateKey' AS Relationship, COUNT(*) AS OrphanRows
FROM dbo.FactHarvestLot AS f LEFT JOIN dbo.DimDate AS d ON d.DateKey = f.HarvestDateKey
WHERE d.DateKey IS NULL
UNION ALL
SELECT 'FactSales.CustomerKey -> DimCustomer.CustomerKey' AS Relationship, COUNT(*) AS OrphanRows
FROM dbo.FactSales AS f LEFT JOIN dbo.DimCustomer AS d ON d.CustomerKey = f.CustomerKey
WHERE d.CustomerKey IS NULL
UNION ALL
SELECT 'FactSales.ProductKey -> DimProduct.ProductKey' AS Relationship, COUNT(*) AS OrphanRows
FROM dbo.FactSales AS f LEFT JOIN dbo.DimProduct AS d ON d.ProductKey = f.ProductKey
WHERE d.ProductKey IS NULL
UNION ALL
SELECT 'FactSales.DateKey -> DimDate.DateKey' AS Relationship, COUNT(*) AS OrphanRows
FROM dbo.FactSales AS f LEFT JOIN dbo.DimDate AS d ON d.DateKey = f.DateKey
WHERE d.DateKey IS NULL
ORDER BY OrphanRows DESC, Relationship;
