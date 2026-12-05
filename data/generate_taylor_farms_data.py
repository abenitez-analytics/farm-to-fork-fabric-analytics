"""
Taylor Farms Portfolio Project — Synthetic Data Generator
============================================================
Generates a full set of dimension and fact tables (as CSVs) matching the
star schema we designed: DimDate, DimFarm, DimProduct, DimDistributionCenter,
DimCustomer, DimTruck, and the facts FactHarvestLot, FactProductionBatch,
FactShipment, FactSensorReading, FactQualityEvent, FactSales.

Design principles baked into the generation logic:
  - Referential integrity: every fact row's foreign keys point to a real
    dimension row, and the "genealogy chain" (lot -> batch -> shipment ->
    sensor readings) is preserved so traceability queries actually work.
  - Deliberately imperfect data: ~5% of shipments get an injected cold
    chain breach, and waste is correlated with how close to expiry a
    product was when sold. A dataset that's too clean makes for a boring,
    unconvincing demo — real operations have variance and failure.
  - Reproducibility: a fixed random seed means you get the same dataset
    every time you run this, which matters once you start building
    Notebooks and DAX measures against it — you don't want the numbers
    shifting under you while you're building reports.
"""

import pandas as pd
import numpy as np
from faker import Faker
from datetime import datetime, timedelta
import random
import os

# ----------------------------------------------------------------------
# STEP 0: Setup
# ----------------------------------------------------------------------
# A fixed seed means every run of this script produces identical output.
# random and numpy each have their own random generators, so both need
# seeding separately. Faker (used for names/addresses) is seeded too.
SEED = 42
random.seed(SEED)
np.random.seed(SEED)
fake = Faker()
Faker.seed(SEED)

# Build the output path relative to wherever this script lives, so it
# works on any machine regardless of username or folder location —
# instead of a path hardcoded to one specific computer.
SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
OUTPUT_DIR = os.path.join(SCRIPT_DIR, "data")
os.makedirs(OUTPUT_DIR, exist_ok=True)

# The two-year window our whole dataset lives in. Every date-driven table
# (harvests, shipments, sales) will fall somewhere in this range.
START_DATE = datetime(2024, 1, 1)
END_DATE = datetime(2025, 12, 31)
TOTAL_DAYS = (END_DATE - START_DATE).days

def random_date(start=START_DATE, end=END_DATE):
    """Return a random datetime uniformly distributed between start and end."""
    delta_days = (end - start).days
    return start + timedelta(days=random.randint(0, delta_days))

def date_key(dt):
    """Convert a datetime to the integer YYYYMMDD format used as DimDate's key."""
    return int(dt.strftime("%Y%m%d"))


# ----------------------------------------------------------------------
# STEP 1: DimDate
# ----------------------------------------------------------------------
# One row per calendar day in our range. This is the standard "date spine"
# every fact table joins to for time intelligence (YoY, rolling averages,
# weekday patterns) in DAX later.
print("Generating DimDate...")
# The date spine runs 90 days PAST the last harvest date. Production,
# shipping, delivery, sensor readings and quality events all happen days
# AFTER harvest, so facts can land in January 2026 even though harvests stop
# on 2025-12-31. A date dimension must cover every date any fact can hold,
# otherwise those rows fall into a "(Blank)" date in Power BI.
# (This uses no random numbers, so every other table is unchanged.)
dates = pd.date_range(START_DATE, END_DATE + timedelta(days=90), freq="D")
dim_date = pd.DataFrame({
    "DateKey": [date_key(d) for d in dates],
    "Date": dates,
    "Year": dates.year,
    "Quarter": dates.quarter,
    "Month": dates.month,
    "MonthName": dates.strftime("%B"),
    "Week": dates.isocalendar().week.values,
    "DayOfWeek": dates.dayofweek + 1,   # 1=Monday ... 7=Sunday
    "IsWeekend": dates.dayofweek.isin([5, 6]),
})
dim_date.to_csv(f"{OUTPUT_DIR}/DimDate.csv", index=False)


# ----------------------------------------------------------------------
# STEP 2: DimFarm
# ----------------------------------------------------------------------
# 15 fictional farms spread across real fresh-produce growing regions.
# Using real regions (Salinas Valley, Yuma, Central Mexico) keeps the
# dataset geographically plausible without naming the real company or
# real farm operators.
print("Generating DimFarm...")
REGIONS = [
    ("Salinas Valley", "CA", "USA"), ("Yuma", "AZ", "USA"),
    ("Imperial Valley", "CA", "USA"), ("Guanajuato", "GTO", "Mexico"),
    ("Baja California", "BC", "Mexico"), ("Santa Maria", "CA", "USA"),
]
farms = []
for i in range(1, 16):
    region, state, country = random.choice(REGIONS)
    farms.append({
        "FarmKey": i,
        "FarmID": f"FARM-{i:03d}",
        "FarmName": f"{fake.last_name()} Family Farms",
        "Region": region,
        "State": state,
        "Country": country,
        "GrowingMethod": random.choices(["Conventional", "Organic"], weights=[70, 30])[0],
    })
dim_farm = pd.DataFrame(farms)
dim_farm.to_csv(f"{OUTPUT_DIR}/DimFarm.csv", index=False)


# ----------------------------------------------------------------------
# STEP 3: DimProduct
# ----------------------------------------------------------------------
# ShelfLifeDays and the safe temperature range (MinTempF/MaxTempF) are the
# two columns that matter most downstream — ShelfLifeDays drives the
# Freshness Index and Waste % measures, and the temp range drives whether
# a sensor reading counts as a "breach" for Cold Chain Compliance %.
print("Generating DimProduct...")
PRODUCTS = [
    ("Spring Mix", "Salad Blends", 10), ("Chopped Romaine", "Salad Blends", 12),
    ("Caesar Kit", "Value-Added", 9), ("Baby Spinach", "Salad Blends", 11),
    ("Broccoli Florets", "Whole Produce", 14), ("Shredded Cabbage", "Whole Produce", 16),
    ("Cauliflower Rice", "Value-Added", 8), ("Kale Blend", "Salad Blends", 10),
    ("Southwest Salad Kit", "Value-Added", 9), ("Celery Sticks", "Whole Produce", 18),
    ("Carrot Chips", "Whole Produce", 20), ("Arugula", "Salad Blends", 8),
    ("Mixed Greens", "Salad Blends", 11), ("Coleslaw Mix", "Whole Produce", 15),
    ("Snap Pea Blend", "Whole Produce", 12), ("Asian Chopped Salad Kit", "Value-Added", 9),
    ("Romaine Hearts", "Whole Produce", 13), ("Power Greens", "Salad Blends", 10),
    ("Cilantro", "Whole Produce", 7), ("Green Beans", "Whole Produce", 14),
]
products = []
for i, (name, category, shelf_life) in enumerate(PRODUCTS, start=1):
    products.append({
        "ProductKey": i,
        "ProductID": f"PROD-{i:03d}",
        "ProductName": name,
        "Category": category,
        "ShelfLifeDays": shelf_life,
        "MinTempF": 33.0,
        "MaxTempF": 41.0,
    })
dim_product = pd.DataFrame(products)
dim_product.to_csv(f"{OUTPUT_DIR}/DimProduct.csv", index=False)


# ----------------------------------------------------------------------
# STEP 4: DimDistributionCenter, DimCustomer, DimTruck
# ----------------------------------------------------------------------
print("Generating DimDistributionCenter, DimCustomer, DimTruck...")

DC_CITIES = [("Salinas", "CA"), ("Dallas", "TX"), ("Chicago", "IL"),
             ("Atlanta", "GA"), ("Allentown", "PA"), ("Phoenix", "AZ")]
dim_dc = pd.DataFrame([
    {"DCKey": i, "DCID": f"DC-{i:02d}", "DCName": f"{city} Distribution Center",
     "City": city, "State": state}
    for i, (city, state) in enumerate(DC_CITIES, start=1)
])
dim_dc.to_csv(f"{OUTPUT_DIR}/DimDistributionCenter.csv", index=False)

dim_customer = pd.DataFrame([
    {"CustomerKey": i, "CustomerID": f"CUST-{i:03d}",
     "CustomerName": fake.company(),
     "ChannelType": random.choices(["Retail", "Foodservice"], weights=[65, 35])[0]}
    for i in range(1, 31)
])
dim_customer.to_csv(f"{OUTPUT_DIR}/DimCustomer.csv", index=False)

dim_truck = pd.DataFrame([
    {"TruckKey": i, "TruckID": f"TRK-{i:03d}", "RefrigerationUnitID": f"RU-{1000+i}"}
    for i in range(1, 41)
])
dim_truck.to_csv(f"{OUTPUT_DIR}/DimTruck.csv", index=False)


# ----------------------------------------------------------------------
# STEP 5: FactHarvestLot
# ----------------------------------------------------------------------
# The start of the traceability chain. Each lot is tied to one farm and
# one product, harvested on a random date, with a realistic weight range.
print("Generating FactHarvestLot...")
N_LOTS = 2000
harvest_lots = []
for i in range(1, N_LOTS + 1):
    harvest_date = random_date()
    harvest_lots.append({
        "LotKey": i,
        "LotID": f"LOT-{i:06d}",
        "FarmKey": random.randint(1, len(dim_farm)),
        "ProductKey": random.randint(1, len(dim_product)),
        "HarvestDateKey": date_key(harvest_date),
        "QuantityHarvestedLbs": round(np.random.normal(5000, 1200), 1),
    })
fact_harvest_lot = pd.DataFrame(harvest_lots)
# Weights shouldn't go negative — clip anything the normal distribution
# pushed below a sane minimum.
fact_harvest_lot["QuantityHarvestedLbs"] = fact_harvest_lot["QuantityHarvestedLbs"].clip(lower=500)
fact_harvest_lot.to_csv(f"{OUTPUT_DIR}/FactHarvestLot.csv", index=False)


# ----------------------------------------------------------------------
# STEP 6: FactProductionBatch
# ----------------------------------------------------------------------
# Each lot becomes 1-3 production batches (a lot might be split across
# multiple packaging runs). ProductionDateKey is always on or shortly
# after HarvestDateKey — produce moves fast from field to processing.
# QuantityProducedUnits is derived from the lot's weight so the numbers
# stay logically connected, not just independently random.
print("Generating FactProductionBatch...")
production_batches = []
batch_key = 1
for _, lot in fact_harvest_lot.iterrows():
    n_batches = random.randint(1, 3)
    # Split the lot's harvested weight across its batches so the sum
    # roughly reflects what was actually harvested.
    split_weights = np.random.dirichlet(np.ones(n_batches)) * lot["QuantityHarvestedLbs"]
    harvest_dt = datetime.strptime(str(lot["HarvestDateKey"]), "%Y%m%d")
    for w in split_weights:
        prod_date = harvest_dt + timedelta(days=random.randint(0, 2))
        production_batches.append({
            "BatchKey": batch_key,
            "BatchID": f"BATCH-{batch_key:06d}",
            "LotKey": lot["LotKey"],
            "ProductKey": lot["ProductKey"],
            "ProductionDateKey": date_key(prod_date),
            # ~0.9 units of finished product per lb of raw harvested weight,
            # as a simple stand-in for processing yield.
            "QuantityProducedUnits": int(w * 0.9),
        })
        batch_key += 1
fact_production_batch = pd.DataFrame(production_batches)
fact_production_batch.to_csv(f"{OUTPUT_DIR}/FactProductionBatch.csv", index=False)


# ----------------------------------------------------------------------
# STEP 7: FactShipment + FactSensorReading (built together)
# ----------------------------------------------------------------------
# Each batch ships out as 1-2 shipments. For every shipment we simulate a
# small trip's worth of sensor readings (one every ~4 hours of transit),
# and for ~5% of shipments we deliberately inject a breach — one or more
# readings outside the product's safe temp range. ColdChainCompliant on
# the shipment is then derived FROM the readings, exactly like it would
# be in a real pipeline (compliance is computed downstream of telemetry,
# not decided upfront).
print("Generating FactShipment and FactSensorReading...")
BREACH_RATE = 0.05
shipments = []
sensor_readings = []
shipment_key = 1
reading_key = 1
product_temp_lookup = dim_product.set_index("ProductKey")[["MinTempF", "MaxTempF"]].to_dict("index")

for _, batch in fact_production_batch.iterrows():
    n_shipments = random.randint(1, 2)
    prod_dt = datetime.strptime(str(batch["ProductionDateKey"]), "%Y%m%d")
    for _ in range(n_shipments):
        ship_dt = prod_dt + timedelta(days=random.randint(0, 1))
        transit_hours = random.randint(6, 30)
        deliver_dt = ship_dt + timedelta(hours=transit_hours)
        truck_key = random.randint(1, len(dim_truck))
        dc_key = random.randint(1, len(dim_dc))
        cust_key = random.randint(1, len(dim_customer))

        is_breach_shipment = random.random() < BREACH_RATE
        safe_min = product_temp_lookup[batch["ProductKey"]]["MinTempF"]
        safe_max = product_temp_lookup[batch["ProductKey"]]["MaxTempF"]

        # Generate a sensor reading roughly every 4 hours of transit.
        n_readings = max(1, transit_hours // 4)
        shipment_has_breach = False
        for r in range(n_readings):
            reading_time = ship_dt + timedelta(hours=r * 4)
            if is_breach_shipment and r == n_readings // 2:
                # Inject the breach reading roughly midway through transit —
                # e.g. a refrigeration unit fault during the trip.
                temp = round(random.uniform(safe_max + 3, safe_max + 12), 1)
                is_breach = True
                shipment_has_breach = True
            else:
                # Normal operation: small natural fluctuation within range.
                temp = round(random.uniform(safe_min + 0.5, safe_max - 0.5), 1)
                is_breach = False
            humidity = round(random.uniform(85, 98), 1)
            sensor_readings.append({
                "ReadingKey": reading_key,
                "TruckKey": truck_key,
                "ShipmentKey": shipment_key,
                "ReadingDateKey": date_key(reading_time),
                "TimestampUTC": reading_time,
                "TempF": temp,
                "HumidityPct": humidity,
                "IsBreach": is_breach,
            })
            reading_key += 1

        shipments.append({
            "ShipmentKey": shipment_key,
            "ShipmentID": f"SHIP-{shipment_key:06d}",
            "BatchKey": batch["BatchKey"],
            "DCKey": dc_key,
            "TruckKey": truck_key,
            "CustomerKey": cust_key,
            "ShipDateKey": date_key(ship_dt),
            "DeliveryDateKey": date_key(deliver_dt),
            "QuantityShippedUnits": int(batch["QuantityProducedUnits"] / n_shipments),
            "ColdChainCompliant": not shipment_has_breach,
        })
        shipment_key += 1

fact_shipment = pd.DataFrame(shipments)
fact_sensor_reading = pd.DataFrame(sensor_readings)
fact_shipment.to_csv(f"{OUTPUT_DIR}/FactShipment.csv", index=False)
fact_sensor_reading.to_csv(f"{OUTPUT_DIR}/FactSensorReading.csv", index=False)


# ----------------------------------------------------------------------
# STEP 8: FactQualityEvent
# ----------------------------------------------------------------------
# Sparse on purpose — 15 events across the whole 2-year dataset. Each is
# tied to a specific lot (so the traceability join path is real) and has
# a variable gap between when the issue was flagged and when the lot's
# full genealogy was traced — this variance is exactly what your
# "Time to Trace" DAX measure will report on.
print("Generating FactQualityEvent...")
EVENT_TYPES = ["Recall", "Customer Complaint", "Internal QA Hold"]
quality_events = []
sampled_lots = fact_harvest_lot.sample(n=15, random_state=SEED)
for i, (_, lot) in enumerate(sampled_lots.iterrows(), start=1):
    harvest_dt = datetime.strptime(str(lot["HarvestDateKey"]), "%Y%m%d")
    trigger_dt = harvest_dt + timedelta(days=random.randint(3, 20),
                                         hours=random.randint(0, 23))
    # Trace time varies widely (1 hour to 3 days) to give the measure
    # something meaningful to show variance on.
    trace_hours = random.choice([1, 2, 4, 8, 12, 24, 36, 48, 72])
    traced_dt = trigger_dt + timedelta(hours=trace_hours)
    quality_events.append({
        "EventKey": i,
        "LotKey": lot["LotKey"],
        "EventDateKey": date_key(trigger_dt),
        "EventType": random.choices(EVENT_TYPES, weights=[15, 60, 25])[0],
        "RecallTriggerTimestamp": trigger_dt,
        "LotFullyTracedTimestamp": traced_dt,
        "UnitsAffected": random.randint(200, 15000),
    })
fact_quality_event = pd.DataFrame(quality_events)
fact_quality_event.to_csv(f"{OUTPUT_DIR}/FactQualityEvent.csv", index=False)


# ----------------------------------------------------------------------
# STEP 9: FactSales
# ----------------------------------------------------------------------
# UnitsDiscarded is the key correlated column: the closer the sale date
# is to the product's shelf-life limit, the higher the discard rate. This
# is what makes Waste % a measure that actually responds to Freshness
# Index in your report, instead of two unrelated random numbers.
print("Generating FactSales...")
N_SALES = 8000
sales = []
product_lookup = dim_product.set_index("ProductKey").to_dict("index")
for i in range(1, N_SALES + 1):
    sale_date = random_date()
    prod_key = random.randint(1, len(dim_product))
    shelf_life = product_lookup[prod_key]["ShelfLifeDays"]

    units_ordered = random.randint(50, 800)
    # Simulate "days of shelf life remaining at time of sale" — lower
    # values mean the product was closer to expiry when sold, which
    # should correlate with more waste.
    days_remaining_at_sale = random.randint(0, shelf_life)
    freshness_ratio = days_remaining_at_sale / shelf_life  # 0 = about to expire, 1 = freshly packed

    # Base waste rate of 2%, rising sharply as freshness_ratio approaches 0.
    waste_rate = 0.02 + (1 - freshness_ratio) * 0.15
    units_discarded = int(units_ordered * min(waste_rate, 0.35))
    units_delivered = units_ordered - random.randint(0, 5)  # small delivery shrinkage, unrelated to waste

    sales.append({
        "SalesKey": i,
        "CustomerKey": random.randint(1, len(dim_customer)),
        "ProductKey": prod_key,
        "DateKey": date_key(sale_date),
        "UnitsOrdered": units_ordered,
        "UnitsDelivered": units_delivered,
        "UnitsDiscarded": units_discarded,
        "Revenue": round(units_ordered * random.uniform(1.8, 4.5), 2),
    })
fact_sales = pd.DataFrame(sales)
fact_sales.to_csv(f"{OUTPUT_DIR}/FactSales.csv", index=False)


# ----------------------------------------------------------------------
# STEP 10: Summary
# ----------------------------------------------------------------------
print("\nDone. Row counts:")
for name, df in [
    ("DimDate", dim_date), ("DimFarm", dim_farm), ("DimProduct", dim_product),
    ("DimDistributionCenter", dim_dc), ("DimCustomer", dim_customer), ("DimTruck", dim_truck),
    ("FactHarvestLot", fact_harvest_lot), ("FactProductionBatch", fact_production_batch),
    ("FactShipment", fact_shipment), ("FactSensorReading", fact_sensor_reading),
    ("FactQualityEvent", fact_quality_event), ("FactSales", fact_sales),
]:
    print(f"  {name:25s} {len(df):>7,} rows")

breach_pct = fact_shipment["ColdChainCompliant"].eq(False).mean() * 100
print(f"\nShipments with a cold chain breach: {breach_pct:.1f}% (target ~5%)")
