"""
Taylor Farms Portfolio Project — Live Cold Chain Sensor Producer
=================================================================
Simulates refrigerated trucks sending temperature/humidity readings in
real time to a Microsoft Fabric Eventstream (Custom Endpoint), which
routes them into an Eventhouse KQL database.

Each event is one JSON message:
    {"TruckID": "TRK-007", "ShipmentID": "SHIP-004211",
     "TimestampUTC": "2026-10-24T15:41:07.123456+00:00",
     "TempF": 37.4, "HumidityPct": 91.8}

Note: we do NOT send an "IsBreach" flag. Real sensors only report
measurements; deciding what counts as a breach is business logic, and
we'll do that downstream in KQL. That keeps the rule changeable in one
place instead of baked into the data.

Usage:
    python sensor_producer.py --dry-run          # prints events, sends nothing
    python sensor_producer.py                    # sends to Fabric
    python sensor_producer.py --trucks 15 --interval 1 --max-ticks 300
"""

import argparse
import json
import os
import random
import sys
import time
from datetime import datetime, timezone

# ----------------------------------------------------------------------
# STEP 0: Business constants
# ----------------------------------------------------------------------
# Same safe range we used in DimProduct (MinTempF / MaxTempF), so the
# real-time layer and the historical warehouse agree on what "breach"
# means.
SAFE_MIN_F = 33.0
SAFE_MAX_F = 41.0
SETPOINT_F = 37.0          # where a healthy refrigeration unit holds the trailer

# Chance, per truck per tick, that its refrigeration unit starts failing.
# 0.2% per tick x 10 trucks means a new fault roughly every 50 ticks
# (~100s at 2s per tick): frequent enough to demo, rare enough to look real.
# In real life this would be tiny; tune with --fault-prob.
DEFAULT_FAULT_PROB = 0.002


# ----------------------------------------------------------------------
# STEP 1: One simulated truck
# ----------------------------------------------------------------------
class Truck:
    """Holds the state of one truck so readings evolve smoothly over time
    (a temperature climbing 1-2°F per reading looks like a real fault;
    random values each tick would look like noise, not a story)."""

    def __init__(self, truck_number: int, shipment_number: int):
        self.truck_id = f"TRK-{truck_number:03d}"        # matches DimTruck.TruckID
        self.shipment_id = f"SHIP-{shipment_number:06d}"  # matches FactShipment.ShipmentID
        self.temp = SETPOINT_F + random.uniform(-1.0, 1.0)
        self.humidity = random.uniform(88.0, 95.0)
        self.fault_ticks_left = 0   # >0 means the cooling unit is failing right now

    def maybe_start_fault(self, fault_prob: float) -> None:
        """Randomly begin a refrigeration fault lasting 15-30 readings."""
        if self.fault_ticks_left == 0 and random.random() < fault_prob:
            self.fault_ticks_left = random.randint(15, 30)

    def step(self) -> dict:
        """Advance the truck by one reading and return the event payload."""
        if self.fault_ticks_left > 0:
            # FAULT: temperature drifts upward toward ~12°F above the safe
            # max, in steps of about 1.2°F plus noise.
            target = SAFE_MAX_F + 12.0
            self.temp += (target - self.temp) * 0.12 + random.gauss(0, 0.3)
            self.fault_ticks_left -= 1
        else:
            # NORMAL: mean-reversion. Each tick pulls the temp 25% of the
            # way back toward the setpoint, plus small random jitter. This
            # also makes the truck recover smoothly after a fault ends.
            self.temp += (SETPOINT_F - self.temp) * 0.25 + random.gauss(0, 0.4)

        # Humidity wanders slowly within a realistic band for produce.
        self.humidity += random.gauss(0, 0.5)
        self.humidity = min(98.0, max(85.0, self.humidity))

        return {
            "TruckID": self.truck_id,
            "ShipmentID": self.shipment_id,
            # ISO 8601 UTC timestamp — Eventstream/KQL parse this as datetime.
            "TimestampUTC": datetime.now(timezone.utc).isoformat(),
            "TempF": round(self.temp, 1),
            "HumidityPct": round(self.humidity, 1),
        }


# ----------------------------------------------------------------------
# STEP 2: Sending to Fabric
# ----------------------------------------------------------------------
def build_sender(dry_run: bool):
    """Return (send_function, close_function).

    Dry-run mode prints instead of sending, so you can verify the data
    shape before touching Fabric. The real sender is created lazily so
    dry-run works even if azure-eventhub isn't installed yet.
    """
    if dry_run:
        def send(events):
            for e in events:
                print(json.dumps(e))
        return send, lambda: None

    # Imported here (not at top) so --dry-run has no extra dependencies.
    from azure.eventhub import EventData, EventHubProducerClient
    from dotenv import load_dotenv

    # Reads key=value lines from a local .env file into environment
    # variables. This keeps the secret out of the source code.
    load_dotenv()
    conn_str = os.getenv("FABRIC_EVENTSTREAM_CONNECTION_STRING")
    event_hub_name = os.getenv("FABRIC_EVENTSTREAM_ENTITY_NAME")  # optional
    if not conn_str:
        sys.exit("Missing FABRIC_EVENTSTREAM_CONNECTION_STRING. "
                 "Create a .env file next to this script (see instructions).")

    # The Eventstream "Custom endpoint" speaks the Event Hubs protocol, so
    # the standard Azure Event Hubs SDK works unchanged. If the connection
    # string already ends with ;EntityPath=..., no event hub name is needed.
    client = EventHubProducerClient.from_connection_string(
        conn_str, eventhub_name=event_hub_name or None
    )

    def send(events):
        # Sending as a batch = one network call for all trucks this tick,
        # far more efficient than one call per event.
        batch = client.create_batch()
        for e in events:
            batch.add(EventData(json.dumps(e)))
        client.send_batch(batch)

    return send, client.close


# ----------------------------------------------------------------------
# STEP 3: Main loop
# ----------------------------------------------------------------------
def main():
    parser = argparse.ArgumentParser(description="Simulated cold chain sensor stream")
    parser.add_argument("--trucks", type=int, default=10, help="number of trucks")
    parser.add_argument("--interval", type=float, default=2.0, help="seconds between readings")
    parser.add_argument("--fault-prob", type=float, default=DEFAULT_FAULT_PROB,
                        help="per-truck per-tick chance of a refrigeration fault")
    parser.add_argument("--max-ticks", type=int, default=0,
                        help="stop after N ticks (0 = run until Ctrl+C)")
    parser.add_argument("--dry-run", action="store_true", help="print events, don't send")
    parser.add_argument("--seed", type=int, default=None, help="fixed seed for repeatable runs")
    args = parser.parse_args()

    if args.seed is not None:
        random.seed(args.seed)

    # Each truck gets a distinct truck number (1..N, same IDs as DimTruck)
    # and a distinct live shipment ID. The live shipment IDs start at
    # 900001 so they never collide with the historical ones in the warehouse.
    trucks = [Truck(truck_number=i, shipment_number=900000 + i)
              for i in range(1, args.trucks + 1)]

    send, close = build_sender(args.dry_run)
    print(f"Streaming {len(trucks)} trucks every {args.interval}s "
          f"({'DRY RUN' if args.dry_run else 'sending to Fabric'}). Ctrl+C to stop.",
          file=sys.stderr)

    tick = 0
    try:
        while True:
            tick += 1
            events = []
            for t in trucks:
                t.maybe_start_fault(args.fault_prob)
                events.append(t.step())
            send(events)

            if args.max_ticks and tick >= args.max_ticks:
                break
            time.sleep(args.interval)
    except KeyboardInterrupt:
        print("\nStopped by user.", file=sys.stderr)
    finally:
        close()


if __name__ == "__main__":
    main()
