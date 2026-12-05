# Fabric Data Agent — setup pack (Farm-to-Fork project)

Synthetic data, inspired by a fresh-cut produce supply chain. Not production data.

## 0. Prerequisites (check once)
- Fabric capacity: paid F2 or higher (or Power BI Premium P1+ with Fabric enabled).
- A Fabric admin must have enabled: "Fabric data agent" tenant setting, the Copilot tenant switch,
  and cross-geo processing for AI if your capacity region requires it.
- Read access to the Warehouse. If the "Data agent" item type is missing under + New item, one of these is the cause.

## 1. Create the agent
1. Workspace -> + New item -> **Data agent**. Name: `FarmToFork_Agent`.
2. The OneLake catalog opens: select **Fresh_Food (Warehouse)** -> Add.
3. In the schema tree, tick ONLY these tables (a small, clear scope answers better than "everything"):
   `dbo.FactShipmentEnriched`, `dbo.LotGenealogy`, `dbo.FactQualityEvent`, `dbo.FactSales`,
   `dbo.DimFarm`, `dbo.DimProduct`, `dbo.DimDistributionCenter`, `dbo.DimCustomer`,
   `dbo.DimTruck`, `dbo.DimDate`.
   Leave out: FactShipment (replaced by FactShipmentEnriched), FactProductionBatch, FactHarvestLot, FactSensorReading.

## 2. Agent instructions  (button: "Data agent instructions" -> paste everything between the lines)
------------------------------------------------------------------------------------------------
You are the analytics assistant for a SYNTHETIC fresh-cut produce supply chain (farm -> production -> distribution center -> customer). All data is fictional and covers Jan 2024 to early 2026; 2026 is a partial year.

## Definitions (always apply)
- Cold chain BREACH: a shipment where at least one sensor reading was outside its product's safe temperature range (DimProduct.MinTempF / MaxTempF, normally 33-41 F). Use dbo.FactShipmentEnriched.ColdChainStatus ('Compliant', 'Breach', 'No Data'). Do NOT use the stored flag LotGenealogy.ColdChainCompliant for compliance results.
- Compliance % = Compliant / (Compliant + Breach). Exclude 'No Data' from the denominator. Breach rate = Breach / (Compliant + Breach).
- Freshness at delivery = share of shelf life left on arrival (1.0 just harvested, 0 expired). Averages must be weighted by QuantityShippedUnits. Bands: Excellent >= 0.85, Good >= 0.70, otherwise Fair.
- Waste % = SUM(UnitsDiscarded) / SUM(UnitsOrdered) from dbo.FactSales. Never average per-row percentages.
- Time to trace (hours) = DATEDIFF(HOUR, RecallTriggerTimestamp, LotFullyTracedTimestamp) in dbo.FactQualityEvent.

## Dates
- Shipments: join dbo.DimDate ON DimDate.DateKey = FactShipmentEnriched.DeliveryDateKey (use ShipDateKey only if the user asks about ship date).
- Sales: FactSales.DateKey. Quality events: FactQualityEvent.EventDateKey. When the user gives no period, say which period you used (default: all dates).

## What the data cannot answer
- FactSales has no link to farms, trucks, distribution centers or shipments. Do not answer waste or revenue by farm/truck/DC. Say it is not available.
- Freshness and waste are generated independently. Never claim that one causes the other; you may show them side by side.
- Every breach is a single out-of-range reading, so breach DURATION is not available.
- UnitsAffected in FactQualityEvent does not reconcile with units shipped in LotGenealogy; mention this if asked to compare them.

## Answer style
- Lead with the number, then one sentence of context. Always state the period and the denominator (e.g. "138 of 3,188 shipments").
- If a group has fewer than 100 shipments, or there are fewer than 20 events, call it a small sample and avoid ranking conclusions.
- Round percentages to 2 decimals; show units with thousands separators.
- If a question is outside the data, say so plainly instead of guessing.
------------------------------------------------------------------------------------------------

## 3. Data source instructions  (select the Warehouse -> Data source instructions)
------------------------------------------------------------------------------------------------
Tables and grain:
- dbo.FactShipmentEnriched: one row per shipment. Keys: FarmKey, ProductKey, DCKey, TruckKey, CustomerKey, LotKey, ShipDateKey, DeliveryDateKey. Metrics: QuantityShippedUnits, ColdChainStatus, IsColdChainCompliant, PeakTempF, LowestTempF, OutOfRangeReadings, FreshnessAtDelivery, FreshnessBand, DaysHarvestToDelivery.
- dbo.LotGenealogy: one row per shipment with readable names (LotID, FarmName, ProductName, ShipmentID, DeliveryDate, CustomerName, ChannelType, DCName, QuantityShippedUnits). Use it for recall/trace questions: "which customers received lot X".
- dbo.FactQualityEvent: one row per quality event (EventType: 'Customer Complaint', 'Internal QA Hold', 'Recall'). To reach the lot's farm, product or customers, join dbo.LotGenealogy ON LotGenealogy.LotKey = FactQualityEvent.LotKey (one event matches several shipment rows).
- dbo.FactSales: one row per order line (UnitsOrdered, UnitsDelivered, UnitsDiscarded, Revenue); join DimProduct (ProductKey), DimCustomer (CustomerKey), DimDate (DateKey).
- Dimensions: DimFarm(FarmKey, FarmName, Region, State, Country, GrowingMethod), DimProduct(ProductKey, ProductName, Category, ShelfLifeDays, MinTempF, MaxTempF), DimDistributionCenter(DCKey, DCName, City, State), DimCustomer(CustomerKey, CustomerName, ChannelType), DimTruck(TruckKey, TruckID, RefrigerationUnitID), DimDate(DateKey, [Date], [Year], Quarter, [Month], MonthName).
Query rules:
- Use T-SQL (TOP, not LIMIT). Bracket reserved words: DimDate.[Date], [Year], [Month].
- Always join dimensions on the integer Key columns, never on names.
- Use CAST(100.0 * numerator / NULLIF(denominator, 0) AS DECIMAL(5,2)) for percentages.
- LotIDs look like 'LOT-000354'; ShipmentIDs like 'SHIP-000292'.
------------------------------------------------------------------------------------------------

## 4. Example queries  (button: "Example queries" -> add question + SQL pairs)
Run each SQL in the Warehouse SQL editor FIRST and compare with the expected result, then paste it.

### 4.1 "What is the overall cold chain compliance?"
```sql
SELECT CAST(100.0 * SUM(CASE WHEN ColdChainStatus = 'Compliant' THEN 1 ELSE 0 END)
       / NULLIF(SUM(CASE WHEN ColdChainStatus IN ('Compliant','Breach') THEN 1 ELSE 0 END), 0)
       AS DECIMAL(5,2)) AS CompliancePct
FROM dbo.FactShipmentEnriched;
```
Expected: 95.64

### 4.2 "Breach rate by distribution center in 2025"
```sql
SELECT dc.DCName,
       COUNT(*) AS Shipments,
       SUM(CASE WHEN s.ColdChainStatus = 'Breach' THEN 1 ELSE 0 END) AS BreachShipments,
       CAST(100.0 * SUM(CASE WHEN s.ColdChainStatus = 'Breach' THEN 1 ELSE 0 END)
            / NULLIF(SUM(CASE WHEN s.ColdChainStatus IN ('Compliant','Breach') THEN 1 ELSE 0 END), 0)
            AS DECIMAL(5,2)) AS BreachRatePct
FROM dbo.FactShipmentEnriched AS s
JOIN dbo.DimDistributionCenter AS dc ON dc.DCKey = s.DCKey
JOIN dbo.DimDate AS d ON d.DateKey = s.DeliveryDateKey
WHERE d.[Year] = 2025
GROUP BY dc.DCName
ORDER BY BreachRatePct DESC;
```
Expected: Dallas 5.47, Phoenix 4.88, Atlanta 4.43, Allentown 4.09, Salinas 3.91, Chicago 3.28 (matches page 2).

### 4.3 "Which customers received lot LOT-000354?"
```sql
SELECT LotID, ShipmentID, DeliveryDate, CustomerName, DCName, QuantityShippedUnits
FROM dbo.LotGenealogy
WHERE LotID = 'LOT-000354'
ORDER BY DeliveryDate;
```
Expected: 3 rows, 4,326 units in total.

### 4.4 "Average hours to trace by event type"
```sql
SELECT EventType,
       COUNT(*) AS Events,
       CAST(AVG(CAST(DATEDIFF(HOUR, RecallTriggerTimestamp, LotFullyTracedTimestamp) AS FLOAT)) AS DECIMAL(6,2)) AS AvgHoursToTrace
FROM dbo.FactQualityEvent
GROUP BY EventType
ORDER BY AvgHoursToTrace DESC;
```
Expected: Internal QA Hold 36.50 (2), Customer Complaint 19.00 (12), Recall 1.00 (1).

### 4.5 "Top 5 farms by breach rate (at least 100 shipments)"
```sql
SELECT TOP 5 f.FarmName,
       COUNT(*) AS Shipments,
       SUM(CASE WHEN s.ColdChainStatus = 'Breach' THEN 1 ELSE 0 END) AS BreachShipments,
       CAST(100.0 * SUM(CASE WHEN s.ColdChainStatus = 'Breach' THEN 1 ELSE 0 END)
            / NULLIF(SUM(CASE WHEN s.ColdChainStatus IN ('Compliant','Breach') THEN 1 ELSE 0 END), 0)
            AS DECIMAL(5,2)) AS BreachRatePct
FROM dbo.FactShipmentEnriched AS s
JOIN dbo.DimFarm AS f ON f.FarmKey = s.FarmKey
GROUP BY f.FarmName
HAVING COUNT(*) >= 100
ORDER BY BreachRatePct DESC;
```
Expected: Henderson 5.69 (439), Robinson 5.66 (424), Walker 5.57 (449), Fowler 5.25 (438), Rhodes 5.21 (365).

### 4.6 "Waste percentage by product category"
```sql
SELECT p.Category,
       SUM(f.UnitsDiscarded) AS UnitsDiscarded,
       SUM(f.UnitsOrdered)   AS UnitsOrdered,
       CAST(100.0 * SUM(f.UnitsDiscarded) / NULLIF(SUM(f.UnitsOrdered), 0) AS DECIMAL(5,2)) AS WastePct
FROM dbo.FactSales AS f
JOIN dbo.DimProduct AS p ON p.ProductKey = f.ProductKey
GROUP BY p.Category
ORDER BY WastePct DESC;
```
Expected: Value-Added 9.52, Salad Blends 9.37, Whole Produce 9.34 (overall 9.39).

### 4.7 "Average freshness at delivery by category"
```sql
SELECT p.Category,
       CAST(SUM(s.FreshnessAtDelivery * s.QuantityShippedUnits) * 1.0
            / NULLIF(SUM(s.QuantityShippedUnits), 0) AS DECIMAL(6,4)) AS AvgFreshnessAtDelivery
FROM dbo.FactShipmentEnriched AS s
JOIN dbo.DimProduct AS p ON p.ProductKey = s.ProductKey
GROUP BY p.Category
ORDER BY AvgFreshnessAtDelivery DESC;
```
Expected: Whole Produce 0.8653, Salad Blends 0.8270, Value-Added 0.8069.

### 4.8 "Revenue by channel"
```sql
SELECT c.ChannelType, CAST(SUM(f.Revenue) AS DECIMAL(14,2)) AS Revenue
FROM dbo.FactSales AS f
JOIN dbo.DimCustomer AS c ON c.CustomerKey = f.CustomerKey
GROUP BY c.ChannelType
ORDER BY Revenue DESC;
```
Expected: Retail about 6,738,684; Foodservice about 3,943,999 (total 10,682,683.26).

## 5. Test questions (ask each in the agent chat; compare with the report)
| Question | Expected |
|---|---|
| How many shipments had a cold chain breach? | 260 of 5,965 (4.36%) |
| What was the breach rate in 2025? | 4.33% (138 of 3,188) |
| Which distribution center had the lowest breach rate in 2025? | Chicago, 3.28% |
| How many quality events were there and how many were recalls? | 15 events, 1 recall |
| How many units did lot LOT-001293 ship, and to how many customers? | 4,491 units, 2 customers |
| What is the waste percentage overall? | 9.39% |
| Which farm has the highest waste percentage? | Not available: sales are not linked to farms. The agent should say so. |
| Does fresher product cause less waste? | No causal claim; shows both side by side if asked. |
| What is the latest temperature of truck TRK-017? | Not in this source (sensor readings are not selected): it should say so. |

## 6. Iterate, then publish
1. Ask the test questions. For any wrong answer, fix the cause in this order: data source instructions -> example query -> table selection. Re-ask.
2. Keep a log of what failed and what fixed it for the README ("How I tuned the agent").
3. When 8 of 9 behave, choose **Publish**, then add a short description. Share only with people who also have read access to the Warehouse.

## 7. Later additions (iteration 2)
- Add the Eventhouse KQL database as a second source so it can answer "what is the latest temperature of TRK-017?" (live data). Give it its own data source instructions (function SensorReadingsTyped, columns, 33-41 F range).
- Semantic model as a source: it reads measures such as Cold Chain Compliance %, but example queries are not supported there. Its behaviour is controlled through Prep for AI on the model (AI instructions, verified answers), and the docs mention size limits on columns and measures, so check that before adding.
