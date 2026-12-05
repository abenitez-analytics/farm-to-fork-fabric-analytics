# ============================================================
# Taylor Farms Portfolio Project
# Notebook 03 — Silver: Freshness at Delivery + Sales/Waste
# ============================================================
# HOW TO USE IN FABRIC
#   1. Run notebooks 01 and 02 FIRST (this one reads silver.lot_genealogy).
#   2. New notebook, attach "fresh_lakehouse" as the default Lakehouse.
#   3. Paste each "# %%" block into its own cell and run in order.
#
# WHAT IT BUILDS
#   silver.shipment_freshness  one row per shipment: how fresh was the
#                              product when it reached the customer?
#   silver.sales_waste         one row per order line, enriched with
#                              product, customer and a WastePct column.
#
# IMPORTANT HONESTY NOTE (put this in your write-up too)
#   factsales has NO shipment key, so freshness and waste can only be
#   compared at product/category level, never row by row. Also, our
#   synthetic generator creates waste independently of shipment
#   freshness, so do NOT claim "fresher deliveries cause less waste".
#   The notebook shows both metrics side by side; it makes no causal claim.
# ============================================================


# %% Cell 1 — Imports and configuration
from pyspark.sql import functions as F

SOURCE_SCHEMA = "dbo"
SILVER_SCHEMA = "silver"

# Freshness bands. FreshnessAtDelivery = share of shelf life LEFT when the
# product arrives (1.0 = just harvested, 0.0 = expired). In our data the
# trip from harvest to delivery takes 0-4 days against 7-20 day shelf
# lives, so the bands sit high; tune them for your own data.
EXCELLENT_MIN = 0.85
GOOD_MIN      = 0.70

def key_to_date(column_name):
    """Turn an integer date key like 20240115 into a real DATE."""
    return F.to_date(F.col(column_name).cast("string"), "yyyyMMdd")


# %% Cell 2 — Load the inputs
genealogy = spark.table(f"{SILVER_SCHEMA}.lot_genealogy")      # from notebook 01
sales     = spark.table(f"{SOURCE_SCHEMA}.factsales")
products  = spark.table(f"{SOURCE_SCHEMA}.dimproduct")
customers = spark.table(f"{SOURCE_SCHEMA}.dimcustomer")

print(f"genealogy: {genealogy.count():>7,}")
print(f"sales    : {sales.count():>7,}")


# %% Cell 3 — Freshness at delivery, per shipment
# DaysRemainingAtDelivery = shelf life minus the days the product spent
#   getting to the customer (DaysHarvestToDelivery came from notebook 01).
# FreshnessAtDelivery = 1 - days / shelfLife, floored at 0 so a product
#   delivered after expiry shows 0, never a negative number.
# F.greatest(a, b) returns the larger of its arguments per row.
# F.when(...).when(...).otherwise(...) is Spark's IF / ELSE IF / ELSE.
freshness = (
    genealogy.select(
        "ShipmentKey", "ShipmentID", "LotID", "FarmID",
        "ProductID", "ProductName", "ProductCategory",
        "CustomerID", "ChannelType", "DCID",
        "HarvestDate", "DeliveryDate",
        "ShelfLifeDays", "DaysHarvestToDelivery", "QuantityShippedUnits",
    )
    .withColumn("DaysRemainingAtDelivery",
                F.col("ShelfLifeDays") - F.col("DaysHarvestToDelivery"))
    .withColumn("FreshnessAtDelivery",
                F.round(F.greatest(F.lit(0.0),
                                   1.0 - F.col("DaysHarvestToDelivery") / F.col("ShelfLifeDays")), 4))
    .withColumn("FreshnessBand",
                F.when(F.col("DaysRemainingAtDelivery") <= 0, "Expired")
                 .when(F.col("FreshnessAtDelivery") >= EXCELLENT_MIN, "Excellent")
                 .when(F.col("FreshnessAtDelivery") >= GOOD_MIN, "Good")
                 .otherwise("Fair"))
)
freshness.show(5, truncate=False)


# %% Cell 4 — Quality checks on freshness (the notebook stops if any fail)
n_fresh = freshness.count()
n_gen   = genealogy.count()

# 1) Same number of rows as the genealogy: nothing lost or duplicated.
assert n_fresh == n_gen, f"Row count changed: {n_gen} in, {n_fresh} out"

# 2) Shelf life must be a positive number: we DIVIDE by it, and a zero or
#    NULL would silently produce NULL/infinite freshness.
bad_shelf = freshness.filter(F.col("ShelfLifeDays").isNull() | (F.col("ShelfLifeDays") <= 0)).count()
assert bad_shelf == 0, f"{bad_shelf} shipments have a missing or non-positive shelf life"

# 3) Freshness must be a real number between 0 and 1.
#    (NULL fails the BETWEEN test too, so NULLs are caught here as well.)
bad_fresh = freshness.filter(~F.col("FreshnessAtDelivery").between(0.0, 1.0)
                             | F.col("FreshnessAtDelivery").isNull()).count()
assert bad_fresh == 0, f"{bad_fresh} shipments have freshness outside 0-1 or NULL"

print(f"Freshness checks passed ({n_fresh:,} shipments).")


# %% Cell 5 — Sales enriched with product, customer and waste
# Left joins again, so an order line with a bad key stays visible as a NULL
# we can catch, instead of vanishing.
# WastePct = units discarded as a share of units ordered (0 if nothing ordered,
# which F.when guards against dividing by zero).
sales_waste = (
    sales.alias("s")
    .join(products.alias("p"),  F.col("s.ProductKey")  == F.col("p.ProductKey"),  "left")
    .join(customers.alias("c"), F.col("s.CustomerKey") == F.col("c.CustomerKey"), "left")
    .select(
        F.col("s.SalesKey").alias("SalesKey"),
        key_to_date("s.DateKey").alias("SaleDate"),
        F.col("p.ProductID").alias("ProductID"),
        F.col("p.ProductName").alias("ProductName"),
        F.col("p.Category").alias("ProductCategory"),
        F.col("p.ShelfLifeDays").alias("ShelfLifeDays"),
        F.col("c.CustomerID").alias("CustomerID"),
        F.col("c.ChannelType").alias("ChannelType"),
        F.col("s.UnitsOrdered").alias("UnitsOrdered"),
        F.col("s.UnitsDelivered").alias("UnitsDelivered"),
        F.col("s.UnitsDiscarded").alias("UnitsDiscarded"),
        F.col("s.Revenue").alias("Revenue"),
    )
    .withColumn("WastePct",
                F.when(F.col("UnitsOrdered") > 0,
                       F.round(100.0 * F.col("UnitsDiscarded") / F.col("UnitsOrdered"), 2))
                 .otherwise(F.lit(0.0)))
)

n_sales_in  = sales.count()
n_sales_out = sales_waste.count()

# 1) No order line lost or duplicated by the joins.
assert n_sales_out == n_sales_in, f"Row count changed: {n_sales_in} in, {n_sales_out} out"

# 2) No NULL keys or dates (orphan product/customer, or unparseable date key).
null_counts = sales_waste.select(
    [F.sum(F.col(c).isNull().cast("int")).alias(c) for c in ["SaleDate", "ProductID", "CustomerID"]]
).first().asDict()
print("NULL counts:", null_counts)
assert all(v == 0 for v in null_counts.values()), f"Orphan keys or bad dates: {null_counts}"

# 3) Business logic: you cannot discard more than was delivered, and no
#    quantity can be negative.
too_much_waste = sales_waste.filter(F.col("UnitsDiscarded") > F.col("UnitsDelivered")).count()
assert too_much_waste == 0, f"{too_much_waste} lines discard more units than were delivered"

negatives = sales_waste.filter(
    (F.col("UnitsOrdered") < 0) | (F.col("UnitsDelivered") < 0)
    | (F.col("UnitsDiscarded") < 0) | (F.col("Revenue") < 0)
).count()
assert negatives == 0, f"{negatives} lines have negative quantities or revenue"

print(f"Sales checks passed ({n_sales_out:,} order lines).")


# %% Cell 6 — Write both Silver tables
spark.sql(f"CREATE SCHEMA IF NOT EXISTS {SILVER_SCHEMA}")

for df, name in [(freshness, "shipment_freshness"), (sales_waste, "sales_waste")]:
    (
        df.write
        .format("delta")
        .mode("overwrite")
        .option("overwriteSchema", "true")
        .saveAsTable(f"{SILVER_SCHEMA}.{name}")
    )
    print(f"Wrote {SILVER_SCHEMA}.{name}")


# %% Cell 7 — See the result: freshness and waste side by side, by category
# Freshness is weighted by UNITS shipped (a 3,000-unit shipment should count
# more than a 300-unit one): sum(freshness * units) / sum(units).
print("Share of shipments in each freshness band:")
(
    spark.table(f"{SILVER_SCHEMA}.shipment_freshness")
    .groupBy("FreshnessBand").count()
    .withColumn("Pct", F.round(100.0 * F.col("count") / n_fresh, 1))
    .orderBy(F.desc("count")).show()
)

fresh_by_cat = (
    spark.table(f"{SILVER_SCHEMA}.shipment_freshness")
    .groupBy("ProductCategory")
    .agg(F.round(F.sum(F.col("FreshnessAtDelivery") * F.col("QuantityShippedUnits"))
                 / F.sum("QuantityShippedUnits"), 3).alias("AvgFreshnessAtDelivery"))
)
waste_by_cat = (
    spark.table(f"{SILVER_SCHEMA}.sales_waste")
    .groupBy("ProductCategory")
    .agg(F.round(100.0 * F.sum("UnitsDiscarded") / F.sum("UnitsOrdered"), 2).alias("WastePct"))
)
print("Freshness at delivery and waste %, by product category (no causal claim):")
fresh_by_cat.join(waste_by_cat, on="ProductCategory").orderBy("ProductCategory").show()
