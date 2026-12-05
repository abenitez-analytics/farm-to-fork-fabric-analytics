# ============================================================
# Taylor Farms Portfolio Project
# Notebook 02 — Silver: Cold Chain Compliance per Shipment
# ============================================================
# HOW TO USE IN FABRIC
#   1. Run notebook 01 FIRST (this one reads silver.lot_genealogy).
#   2. New notebook, attach "fresh_lakehouse" as the default Lakehouse.
#   3. Paste each "# %%" block into its own cell and run in order.
#
# WHAT IT DOES
#   The Bronze table factshipment has a stored flag,
#   ColdChainCompliant. That flag is just a LABEL somebody (or some
#   upstream system) set. The ground truth is the sensor readings.
#   This notebook:
#     1. recomputes compliance for every shipment from the readings,
#        using each product's own safe temperature range;
#     2. compares it with the stored flag (reconciliation);
#     3. writes silver.shipment_cold_chain with both side by side.
#   WHERE YOU SEE AGREE / DISAGREE:
#     - the column FlagMatches (true = they agree) in the output table
#     - the reconciliation matrix printed in cell 5
#     - the mismatch list printed in cell 5 (empty when all agree)
#     - cell 7 injects 5 deliberate errors so you can watch it catch them
# ============================================================


# %% Cell 1 — Imports and configuration
from pyspark.sql import functions as F

SOURCE_SCHEMA = "dbo"       # raw Bronze tables
SILVER_SCHEMA = "silver"    # curated tables (notebook 01 created this schema)


# %% Cell 2 — Load the inputs
readings  = spark.table(f"{SOURCE_SCHEMA}.factsensorreading")   # ~24,500 sensor pings
shipments = spark.table(f"{SOURCE_SCHEMA}.factshipment")
products  = spark.table(f"{SOURCE_SCHEMA}.dimproduct")          # holds MinTempF / MaxTempF
genealogy = spark.table(f"{SILVER_SCHEMA}.lot_genealogy")       # from notebook 01

print(f"readings : {readings.count():>7,}")
print(f"shipments: {shipments.count():>7,}")


# %% Cell 3 — Each shipment's safe temperature range
# We do NOT hardcode 33-41 °F. Each shipment knows its ProductID (from the
# genealogy table), and each product defines its own safe range in
# dimproduct. A future product with a different range just works.
limits = (
    genealogy.select("ShipmentKey", "ShipmentID", "ProductID")
    .join(products.select("ProductID", "MinTempF", "MaxTempF"), on="ProductID", how="left")
)
limits.show(5, truncate=False)


# %% Cell 4 — The reusable calculation
# Wrapped in a function so cell 7 can run the SAME logic on deliberately
# corrupted flags to prove the check works.
#   stored = a DataFrame with two columns: ShipmentKey, StoredCompliant
#            (the label we want to audit).
def build_shipment_cold_chain(stored):
    # a) Tag every reading as in/out of range for ITS shipment's product.
    #    The join on ShipmentKey gives each reading its limits.
    per_reading = (
        readings.join(limits.select("ShipmentKey", "MinTempF", "MaxTempF"), on="ShipmentKey", how="inner")
        .withColumn("OutOfRange", (F.col("TempF") < F.col("MinTempF")) | (F.col("TempF") > F.col("MaxTempF")))
    )

    # b) Collapse readings to ONE row per shipment.
    #    F.when(cond, value) with no otherwise() gives NULL when the
    #    condition is false, and min() ignores NULLs, so
    #    min(when(OutOfRange, time)) = time of the FIRST out-of-range reading.
    per_shipment = per_reading.groupBy("ShipmentKey").agg(
        F.count("*").alias("ReadingCount"),
        F.min("TempF").alias("LowestTempF"),
        F.max("TempF").alias("PeakTempF"),
        F.sum(F.col("OutOfRange").cast("int")).alias("OutOfRangeReadings"),
        F.min(F.when(F.col("OutOfRange"), F.col("TimestampUTC"))).alias("FirstBreachTime"),
    )

    # c) Start from LIMITS (every shipment) and LEFT join, so a shipment
    #    with zero readings is kept instead of silently dropped.
    result = (
        limits.select("ShipmentKey", "ShipmentID", "ProductID")
        .join(per_shipment, on="ShipmentKey", how="left")
        .join(stored, on="ShipmentKey", how="left")
        .withColumn("ReadingCount", F.coalesce(F.col("ReadingCount"), F.lit(0)))
        .withColumn("OutOfRangeReadings", F.coalesce(F.col("OutOfRangeReadings"), F.lit(0)))
    )

    # d) What the SENSORS say: three states, not two.
    #    "No Data" (no readings) is NOT the same as "Compliant".
    result = result.withColumn(
        "ComputedStatus",
        F.when(F.col("ReadingCount") == 0, "No Data")
         .when(F.col("OutOfRangeReadings") > 0, "Breach")
         .otherwise("Compliant"),
    )

    # e) What the stored LABEL says, as the same vocabulary.
    result = result.withColumn(
        "StoredStatus",
        F.when(F.col("StoredCompliant").isNull(), "Unknown")
         .when(F.col("StoredCompliant"), "Compliant")
         .otherwise("Breach"),
    )

    # f) THE RECONCILIATION: do the label and the sensors agree?
    return result.withColumn("FlagMatches", F.col("ComputedStatus") == F.col("StoredStatus"))


# %% Cell 5 — Reconcile the REAL stored flags
stored_real = shipments.select("ShipmentKey", F.col("ColdChainCompliant").alias("StoredCompliant"))
cold_chain = build_shipment_cold_chain(stored_real).cache()   # cache: we reuse it several times

total      = cold_chain.count()
agree      = cold_chain.filter(F.col("FlagMatches")).count()
disagree   = total - agree
print(f"Shipments checked : {total:,}")
print(f"Flag AGREES       : {agree:,}  ({100.0 * agree / total:.2f}%)")
print(f"Flag DISAGREES    : {disagree:,}")

# The matrix: rows = what the sensors say, columns = what the label says.
# The diagonal (Compliant/Compliant, Breach/Breach) is agreement; any
# count OFF the diagonal is a mismatch worth investigating.
print("\nReconciliation matrix (rows = sensors, columns = stored flag):")
cold_chain.groupBy("ComputedStatus").pivot("StoredStatus").count().show()

# The actual disagreeing shipments (empty when everything matches).
print("Disagreeing shipments (first 20):")
(
    cold_chain.filter(~F.col("FlagMatches"))
    .select("ShipmentID", "ComputedStatus", "StoredStatus", "ReadingCount", "PeakTempF")
    .show(20, truncate=False)
)


# %% Cell 6 — Write the Silver table
# This table is the single source of truth for cold chain compliance.
# The Power BI measure Cold Chain Compliance % should be built on
# ComputedStatus (from the sensors), not on the stored flag.
spark.sql(f"CREATE SCHEMA IF NOT EXISTS {SILVER_SCHEMA}")
(
    cold_chain.write
    .format("delta")
    .mode("overwrite")
    .option("overwriteSchema", "true")
    .saveAsTable(f"{SILVER_SCHEMA}.shipment_cold_chain")
)
print(f"Wrote {SILVER_SCHEMA}.shipment_cold_chain")


# %% Cell 7 — Prove the check works: inject 5 deliberate errors
# Our real data agrees 100%, so cell 5 shows no disagreements. To see
# what a DISAGREEMENT looks like, we corrupt the flags of 5 shipments IN
# MEMORY ONLY (nothing is written) and run the same function.
#   ~F.col(...) flips a boolean (true <-> false).
# We pick shipments whose flag CURRENTLY AGREES with the sensors. Flipping
# one of those is guaranteed to create a NEW mismatch, and any real
# mismatches already found in cell 5 can't confuse the test.
bad_keys = [
    r["ShipmentKey"]
    for r in cold_chain.filter(F.col("FlagMatches"))
                       .orderBy("ShipmentKey").select("ShipmentKey").limit(5).collect()
]

stored_corrupted = stored_real.withColumn(
    "StoredCompliant",
    F.when(F.col("ShipmentKey").isin(bad_keys), ~F.col("StoredCompliant"))
     .otherwise(F.col("StoredCompliant")),
)

test = build_shipment_cold_chain(stored_corrupted)

# Judge the control ONLY on the 5 shipments we corrupted.
caught = test.filter(~F.col("FlagMatches") & F.col("ShipmentKey").isin(bad_keys))

print(f"Flags deliberately corrupted : {len(bad_keys)}")
print(f"Of those, caught by the check: {caught.count()}")
caught.select("ShipmentID", "ComputedStatus", "StoredStatus", "ReadingCount", "PeakTempF").show(truncate=False)
assert caught.count() == len(bad_keys), "The reconciliation missed a corrupted flag!"
print("The control catches every injected error.")
