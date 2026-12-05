/* ============================================================
   Fix: DECIMAL -> FLOAT for columns sourced from pandas float64
   ============================================================
   Fabric Warehouse's COPY command (used behind the scenes by the
   Copy job) requires the destination column type to match the
   physical Parquet type of the source exactly. pandas float64
   columns land as Parquet's DOUBLE type, and DECIMAL is not
   considered a valid match for DOUBLE — only FLOAT is.

   These columns aren't part of any PRIMARY KEY or FOREIGN KEY, so
   it's safe to drop and re-add them directly. Because DROP COLUMN
   deletes any data already in that column, this only matters if a
   table partially loaded before failing — since our Copy job has
   "Overwrite destination on full load" checked, re-running the
   whole job afterward will refill everything correctly regardless.

   ADD COLUMN must create the new column as NULLable — Fabric
   Warehouse currently only allows adding nullable columns via
   ALTER TABLE, so we can't recreate these as NOT NULL directly.
   That's fine for now: our data has no real nulls, this is just a
   metadata restriction, and reporting/DAX won't be affected by a
   column being nullable versus not.
   ============================================================ */

-- DimProduct
ALTER TABLE DimProduct DROP COLUMN MinTempF;
ALTER TABLE DimProduct DROP COLUMN MaxTempF;
ALTER TABLE DimProduct ADD MinTempF FLOAT NULL;
ALTER TABLE DimProduct ADD MaxTempF FLOAT NULL;

-- FactHarvestLot
ALTER TABLE FactHarvestLot DROP COLUMN QuantityHarvestedLbs;
ALTER TABLE FactHarvestLot ADD QuantityHarvestedLbs FLOAT NULL;

-- FactSensorReading
ALTER TABLE FactSensorReading DROP COLUMN TempF;
ALTER TABLE FactSensorReading DROP COLUMN HumidityPct;
ALTER TABLE FactSensorReading ADD TempF FLOAT NULL;
ALTER TABLE FactSensorReading ADD HumidityPct FLOAT NULL;

-- FactSales
ALTER TABLE FactSales DROP COLUMN Revenue;
ALTER TABLE FactSales ADD Revenue FLOAT NULL;
