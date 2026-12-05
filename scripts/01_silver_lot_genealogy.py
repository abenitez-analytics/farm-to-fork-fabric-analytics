# ============================================================
# Taylor Farms Portfolio Project
# Notebook 01 — Silver: Lot Genealogy (farm-to-fork traceability)
# ============================================================
# HOW TO USE IN FABRIC
#   1. Open a new Notebook in your workspace and attach the
#      "fresh_lakehouse" Lakehouse as the default Lakehouse (left panel).
#   2. Each block below starts with "# %%". Paste each block into its
#      OWN notebook cell, in order, and run them one at a time.
#   3. Language must be PySpark (Python).
#
# WHAT IT BUILDS
#   silver.lot_genealogy: ONE row per shipment, carrying everything
#   upstream of it (batch -> lot -> farm -> product) and downstream
#   (customer, distribution center, truck). A recall question like
#   "which customers received product from lot X?" becomes a single
#   filter instead of a 6-table join.
# ============================================================


# %% Cell 1 — Imports and configuration
# "functions as F" gives us column functions (col, to_date, datediff...).
from pyspark.sql import functions as F

# Where the raw (Bronze) tables live and where Silver tables will go.
# Your SHOW TABLES output showed the Bronze tables in the "dbo" schema.
SOURCE_SCHEMA = "dbo"
SILVER_SCHEMA = "silver"

def read_bronze(table_name):
    """Read one Bronze table as a Spark DataFrame, e.g. read_bronze('factshipment')."""
    return spark.table(f"{SOURCE_SCHEMA}.{table_name}")


# %% Cell 2 — Load the tables we need
# A DataFrame is a lazy description of the data. Nothing is read until
# we run an action (show, count, write), so loading all of these is cheap.
lots       = read_bronze("factharvestlot")
batches    = read_bronze("factproductionbatch")
shipments  = read_bronze("factshipment")
farms      = read_bronze("dimfarm")
products   = read_bronze("dimproduct")
customers  = read_bronze("dimcustomer")
dcs        = read_bronze("dimdistributioncenter")
trucks     = read_bronze("dimtruck")

# Quick look at row counts so we know the inputs are what we expect
# (lots 2,000 / batches 3,989 / shipments 5,965).
for name, df in [("lots", lots), ("batches", batches), ("shipments", shipments)]:
    print(f"{name:10s} {df.count():>7,} rows")


# %% Cell 3 — Helper: turn an integer date key into a real date
# Our date keys look like 20240115 (an integer). We cast to string first
# and then parse it with the pattern yyyyMMdd to get a proper DATE.
def key_to_date(column_name):
    return F.to_date(F.col(column_name).cast("string"), "yyyyMMdd")


# %% Cell 4 — Build the genealogy by joining along the traceability chain
# Start from SHIPMENTS (the grain we want: one row per shipment) and walk
# backwards: shipment -> batch -> lot -> farm/product, and sideways to
# customer / DC / truck.
#
# We use LEFT joins on purpose. A left join keeps every shipment even if
# a key is missing in a dimension, so bad data shows up as NULLs we can
# detect in the quality checks (cell 5). An INNER join would silently
# DROP those shipments, which is the worst kind of data bug.
#
# .alias("s") etc. gives each table a short name so we can say
# F.col("s.BatchKey") and avoid ambiguity, because many tables share
# column names like LotKey or ProductKey.
genealogy = (
    shipments.alias("s")
    .join(batches.alias("b"),   F.col("s.BatchKey")    == F.col("b.BatchKey"),    "left")
    .join(lots.alias("l"),      F.col("b.LotKey")      == F.col("l.LotKey"),      "left")
    .join(farms.alias("f"),     F.col("l.FarmKey")     == F.col("f.FarmKey"),     "left")
    .join(products.alias("p"),  F.col("l.ProductKey")  == F.col("p.ProductKey"),  "left")
    .join(customers.alias("c"), F.col("s.CustomerKey") == F.col("c.CustomerKey"), "left")
    .join(dcs.alias("dc"),      F.col("s.DCKey")       == F.col("dc.DCKey"),      "left")
    .join(trucks.alias("t"),    F.col("s.TruckKey")    == F.col("t.TruckKey"),    "left")
    .select(
        # --- Origin: where the product came from
        F.col("l.LotKey").alias("LotKey"),
        F.col("l.LotID").alias("LotID"),
        F.col("f.FarmID").alias("FarmID"),
        F.col("f.FarmName").alias("FarmName"),
        F.col("f.Region").alias("FarmRegion"),
        F.col("f.Country").alias("FarmCountry"),
        F.col("f.GrowingMethod").alias("GrowingMethod"),
        F.col("p.ProductID").alias("ProductID"),
        F.col("p.ProductName").alias("ProductName"),
        F.col("p.Category").alias("ProductCategory"),
        F.col("p.ShelfLifeDays").alias("ShelfLifeDays"),
        key_to_date("l.HarvestDateKey").alias("HarvestDate"),
        F.col("l.QuantityHarvestedLbs").alias("QuantityHarvestedLbs"),
        # --- Processing: the production batch made from the lot
        F.col("b.BatchKey").alias("BatchKey"),
        F.col("b.BatchID").alias("BatchID"),
        key_to_date("b.ProductionDateKey").alias("ProductionDate"),
        F.col("b.QuantityProducedUnits").alias("QuantityProducedUnits"),
        # --- Distribution: the shipment itself
        F.col("s.ShipmentKey").alias("ShipmentKey"),
        F.col("s.ShipmentID").alias("ShipmentID"),
        key_to_date("s.ShipDateKey").alias("ShipDate"),
        key_to_date("s.DeliveryDateKey").alias("DeliveryDate"),
        F.col("s.QuantityShippedUnits").alias("QuantityShippedUnits"),
        F.col("s.ColdChainCompliant").alias("ColdChainCompliant"),
        F.col("t.TruckID").alias("TruckID"),
        F.col("dc.DCID").alias("DCID"),
        F.col("dc.DCName").alias("DCName"),
        F.col("dc.City").alias("DCCity"),
        # --- Destination: who received it
        F.col("c.CustomerID").alias("CustomerID"),
        F.col("c.CustomerName").alias("CustomerName"),
        F.col("c.ChannelType").alias("ChannelType"),
    )
    # Derived column: how many days passed between harvest and delivery.
    # datediff(end, start) = end - start in days. Feeds the Freshness Index.
    .withColumn("DaysHarvestToDelivery", F.datediff(F.col("DeliveryDate"), F.col("HarvestDate")))
)

genealogy.printSchema()


# %% Cell 5 — Data quality checks (the notebook STOPS if any fail)
# Each check compares a number against what it must be. "assert" raises
# an error with our message when the condition is False, which halts the
# notebook, so bad data never reaches the Silver table.
total_rows      = genealogy.count()
shipment_rows   = shipments.count()
distinct_ships  = genealogy.select("ShipmentID").distinct().count()

# 1) No shipment lost or duplicated by the joins (a join on a non-unique
#    key can multiply rows, a missing key can drop them).
assert total_rows == shipment_rows, \
    f"Row count changed: {shipment_rows} shipments in, {total_rows} rows out"

# 2) Exactly one row per shipment.
assert distinct_ships == total_rows, "Duplicate ShipmentIDs in genealogy"

# 3) No NULL keys: a NULL here means a shipment points at a batch, lot,
#    farm, product, customer, DC or truck that doesn't exist.
key_columns = ["LotID", "BatchID", "FarmID", "ProductID", "CustomerID", "DCID", "TruckID"]
null_counts = genealogy.select(
    [F.sum(F.col(c).isNull().cast("int")).alias(c) for c in key_columns]
).first().asDict()
print("NULL key counts:", null_counts)
assert all(v == 0 for v in null_counts.values()), f"Orphan keys found: {null_counts}"

# 4) Dates must have parsed. to_date() returns NULL (not an error) when a
#    date key is malformed, and a NULL slips through the "< 0" test in
#    check 5 because NULL < 0 is NULL, not True. So we check for it first.
null_dates = genealogy.filter(
    F.col("HarvestDate").isNull() | F.col("ProductionDate").isNull()
    | F.col("ShipDate").isNull() | F.col("DeliveryDate").isNull()
).count()
assert null_dates == 0, f"{null_dates} shipments have an unparseable date key"

# 5) Time must flow forward: harvest can't be after delivery.
negative_days = genealogy.filter(F.col("DaysHarvestToDelivery") < 0).count()
assert negative_days == 0, f"{negative_days} shipments delivered before harvest"

print(f"All quality checks passed ({total_rows:,} shipments).")


# %% Cell 6 — Write the Silver table
# CREATE SCHEMA keeps Silver separate from the raw Bronze tables inside
# the same Lakehouse. mode("overwrite") replaces the table on each run,
# so the notebook is safe to re-run (idempotent). overwriteSchema lets the
# table pick up new columns if we add them later.
spark.sql(f"CREATE SCHEMA IF NOT EXISTS {SILVER_SCHEMA}")

(
    genealogy.write
    .format("delta")
    .mode("overwrite")
    .option("overwriteSchema", "true")
    .saveAsTable(f"{SILVER_SCHEMA}.lot_genealogy")
)

print(f"Wrote {SILVER_SCHEMA}.lot_genealogy")


# %% Cell 7 — Prove it works: simulate a recall trace
# Pick the quality event with the most units affected, then ask the
# question a food-safety team asks: "where did this lot go?"
# Before Silver, this took a 6-table join. Now it's one filter.
events = read_bronze("factqualityevent")
recall_lot_key = events.orderBy(F.desc("UnitsAffected")).first()["LotKey"]

silver = spark.table(f"{SILVER_SCHEMA}.lot_genealogy")
trace = silver.filter(F.col("LotKey") == recall_lot_key)

print("Every shipment that came from the recalled lot:")
(
    trace
    .select("LotID", "FarmName", "ProductName", "BatchID", "ShipmentID",
            "DeliveryDate", "CustomerName", "DCName", "QuantityShippedUnits")
    .orderBy("DeliveryDate")
    .show(truncate=False)
)

print("Recall impact summary:")
(
    trace.agg(
        F.countDistinct("BatchID").alias("Batches"),
        F.countDistinct("ShipmentID").alias("Shipments"),
        F.countDistinct("CustomerName").alias("Customers"),
        F.sum("QuantityShippedUnits").alias("UnitsShipped"),
    ).show()
)
