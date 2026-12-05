/* ============================================================
   Taylor Farms Portfolio Project
   AI layer — validation of the Data Agent configuration pack
   RUN IN THE WAREHOUSE (SQL query editor). Synthetic data.

   WHAT IT DOES
   Re-computes the answers behind the example queries in
   10_data_agent_setup.md and compares each one with the value
   we verified earlier (Python/DAX/report). Every row should say PASS.
   Take a screenshot of the result for docs/ai-layer/.
   ============================================================ */

SELECT Test,
       Actual,
       Expected,
       CASE WHEN ABS(Actual - Expected) <= Tolerance THEN 'PASS' ELSE 'FAIL' END AS Result
FROM (
    SELECT '01 Total shipments' AS Test,
           CAST((SELECT COUNT(*) FROM dbo.FactShipmentEnriched) AS FLOAT) AS Actual,
           CAST(5965 AS FLOAT) AS Expected, CAST(0 AS FLOAT) AS Tolerance
    UNION ALL
    SELECT '02 Breach shipments',
           CAST((SELECT COUNT(*) FROM dbo.FactShipmentEnriched WHERE ColdChainStatus = 'Breach') AS FLOAT),
           260, 0
    UNION ALL
    SELECT '03 Overall compliance % (example 4.1)',
           CAST((SELECT 100.0 * SUM(CASE WHEN ColdChainStatus = 'Compliant' THEN 1 ELSE 0 END)
                        / NULLIF(SUM(CASE WHEN ColdChainStatus IN ('Compliant','Breach') THEN 1 ELSE 0 END), 0)
                 FROM dbo.FactShipmentEnriched) AS FLOAT),
           95.64, 0.01
    UNION ALL
    SELECT '04 Chicago breach rate 2025 % (example 4.2)',
           CAST((SELECT 100.0 * SUM(CASE WHEN s.ColdChainStatus = 'Breach' THEN 1 ELSE 0 END) / COUNT(*)
                 FROM dbo.FactShipmentEnriched AS s
                 JOIN dbo.DimDistributionCenter AS dc ON dc.DCKey = s.DCKey
                 JOIN dbo.DimDate AS d ON d.DateKey = s.DeliveryDateKey
                 WHERE d.[Year] = 2025 AND dc.DCName LIKE 'Chicago%') AS FLOAT),
           3.28, 0.01
    UNION ALL
    SELECT '05 Units in trace of LOT-000354 (example 4.3)',
           CAST((SELECT SUM(QuantityShippedUnits) FROM dbo.LotGenealogy WHERE LotID = 'LOT-000354') AS FLOAT),
           4326, 0
    UNION ALL
    SELECT '06 Units in trace of recall LOT-001293',
           CAST((SELECT SUM(QuantityShippedUnits) FROM dbo.LotGenealogy WHERE LotID = 'LOT-001293') AS FLOAT),
           4491, 0
    UNION ALL
    SELECT '07 Avg hours to trace, customer complaints (example 4.4)',
           CAST((SELECT AVG(CAST(DATEDIFF(HOUR, RecallTriggerTimestamp, LotFullyTracedTimestamp) AS FLOAT))
                 FROM dbo.FactQualityEvent WHERE EventType = 'Customer Complaint') AS FLOAT),
           19.0, 0.01
    UNION ALL
    SELECT '08 Henderson breach rate % (example 4.5)',
           CAST((SELECT 100.0 * SUM(CASE WHEN s.ColdChainStatus = 'Breach' THEN 1 ELSE 0 END) / COUNT(*)
                 FROM dbo.FactShipmentEnriched AS s
                 JOIN dbo.DimFarm AS f ON f.FarmKey = s.FarmKey
                 WHERE f.FarmName = 'Henderson Family Farms') AS FLOAT),
           5.69, 0.01
    UNION ALL
    SELECT '09 Waste % Value-Added (example 4.6)',
           CAST((SELECT 100.0 * SUM(f.UnitsDiscarded) / NULLIF(SUM(f.UnitsOrdered), 0)
                 FROM dbo.FactSales AS f
                 JOIN dbo.DimProduct AS p ON p.ProductKey = f.ProductKey
                 WHERE p.Category = 'Value-Added') AS FLOAT),
           9.52, 0.01
    UNION ALL
    SELECT '10 Freshness at delivery, Whole Produce (example 4.7)',
           CAST((SELECT SUM(s.FreshnessAtDelivery * s.QuantityShippedUnits) * 1.0 / NULLIF(SUM(s.QuantityShippedUnits), 0)
                 FROM dbo.FactShipmentEnriched AS s
                 JOIN dbo.DimProduct AS p ON p.ProductKey = s.ProductKey
                 WHERE p.Category = 'Whole Produce') AS FLOAT),
           0.8653, 0.0001
    UNION ALL
    SELECT '11 Retail revenue (example 4.8)',
           CAST((SELECT SUM(f.Revenue)
                 FROM dbo.FactSales AS f
                 JOIN dbo.DimCustomer AS c ON c.CustomerKey = f.CustomerKey
                 WHERE c.ChannelType = 'Retail') AS FLOAT),
           6738684, 1
) AS checks
ORDER BY Test;
