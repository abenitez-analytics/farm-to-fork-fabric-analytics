/* ============================================================
   Taylor Farms Portfolio Project — Warehouse Schema (Gold layer)
   CORRECTED VERSION
   ============================================================
   Fabric Warehouse does NOT allow PRIMARY KEY / FOREIGN KEY /
   UNIQUE constraints to be declared inline inside CREATE TABLE —
   not even with NOT ENFORCED. Microsoft's own docs are explicit:
   "It is not possible to create these inline within a CREATE
   TABLE statement. Use ALTER TABLE instead."

   So the pattern for every table here is:
     1. CREATE TABLE with just column names, types, and NOT NULL
     2. ALTER TABLE ... ADD CONSTRAINT ... (run after ALL tables exist,
        since foreign keys reference other tables)

   Reminder: NOT ENFORCED still means these constraints are
   metadata only — Fabric Warehouse does not reject bad inserts
   because of them. They exist for the query optimizer and for
   Power BI / the Fabric Data Agent to read your model's shape.
   ============================================================ */


/* ------------------------------------------------------------
   PART 1 — CREATE TABLES (columns only, no constraints)
   ------------------------------------------------------------ */

CREATE TABLE DimDate (
    DateKey        INT          NOT NULL,
    [Date]         DATE         NOT NULL,
    [Year]         INT          NOT NULL,
    Quarter        INT          NOT NULL,
    [Month]        INT          NOT NULL,
    MonthName      VARCHAR(20)  NOT NULL,
    Week           INT          NOT NULL,
    DayOfWeek      INT          NOT NULL,
    IsWeekend      BIT          NOT NULL
);

CREATE TABLE DimFarm (
    FarmKey        INT          NOT NULL,
    FarmID         VARCHAR(20)  NOT NULL,
    FarmName       VARCHAR(100) NOT NULL,
    Region         VARCHAR(50)  NOT NULL,
    [State]        VARCHAR(10)  NOT NULL,
    Country        VARCHAR(50)  NOT NULL,
    GrowingMethod  VARCHAR(20)  NOT NULL
);

CREATE TABLE DimProduct (
    ProductKey     INT           NOT NULL,
    ProductID      VARCHAR(20)   NOT NULL,
    ProductName    VARCHAR(100)  NOT NULL,
    Category       VARCHAR(50)   NOT NULL,
    ShelfLifeDays  INT           NOT NULL,
    MinTempF       DECIMAL(5,2)  NOT NULL,
    MaxTempF       DECIMAL(5,2)  NOT NULL
);

CREATE TABLE DimDistributionCenter (
    DCKey          INT          NOT NULL,
    DCID           VARCHAR(20)  NOT NULL,
    DCName         VARCHAR(100) NOT NULL,
    City           VARCHAR(50)  NOT NULL,
    [State]        VARCHAR(10)  NOT NULL
);

CREATE TABLE DimCustomer (
    CustomerKey    INT          NOT NULL,
    CustomerID     VARCHAR(20)  NOT NULL,
    CustomerName   VARCHAR(100) NOT NULL,
    ChannelType    VARCHAR(20)  NOT NULL
);

CREATE TABLE DimTruck (
    TruckKey              INT          NOT NULL,
    TruckID               VARCHAR(20)  NOT NULL,
    RefrigerationUnitID   VARCHAR(20)  NOT NULL
);

CREATE TABLE FactHarvestLot (
    LotKey                 INT           NOT NULL,
    LotID                  VARCHAR(20)   NOT NULL,
    FarmKey                INT           NOT NULL,
    ProductKey             INT           NOT NULL,
    HarvestDateKey         INT           NOT NULL,
    QuantityHarvestedLbs   DECIMAL(10,1) NOT NULL
);

CREATE TABLE FactProductionBatch (
    BatchKey               INT           NOT NULL,
    BatchID                VARCHAR(20)   NOT NULL,
    LotKey                 INT           NOT NULL,
    ProductKey             INT           NOT NULL,
    ProductionDateKey      INT           NOT NULL,
    QuantityProducedUnits  INT           NOT NULL
);

CREATE TABLE FactShipment (
    ShipmentKey            INT          NOT NULL,
    ShipmentID             VARCHAR(20)  NOT NULL,
    BatchKey               INT          NOT NULL,
    DCKey                  INT          NOT NULL,
    TruckKey               INT          NOT NULL,
    CustomerKey            INT          NOT NULL,
    ShipDateKey            INT          NOT NULL,
    DeliveryDateKey        INT          NOT NULL,
    QuantityShippedUnits   INT          NOT NULL,
    ColdChainCompliant     BIT          NOT NULL
);

CREATE TABLE FactSensorReading (
    ReadingKey       INT           NOT NULL,
    TruckKey         INT           NOT NULL,
    ShipmentKey      INT           NOT NULL,
    ReadingDateKey   INT           NOT NULL,
    TimestampUTC     DATETIME2(0)  NOT NULL,
    TempF            DECIMAL(5,2)  NOT NULL,
    HumidityPct      DECIMAL(5,2)  NOT NULL,
    IsBreach         BIT           NOT NULL
);

CREATE TABLE FactQualityEvent (
    EventKey                    INT           NOT NULL,
    LotKey                      INT           NOT NULL,
    EventDateKey                INT           NOT NULL,
    EventType                   VARCHAR(30)   NOT NULL,
    RecallTriggerTimestamp      DATETIME2(0)  NOT NULL,
    LotFullyTracedTimestamp     DATETIME2(0)  NOT NULL,
    UnitsAffected                INT          NOT NULL
);

CREATE TABLE FactSales (
    SalesKey         INT           NOT NULL,
    CustomerKey      INT           NOT NULL,
    ProductKey       INT           NOT NULL,
    DateKey          INT           NOT NULL,
    UnitsOrdered     INT           NOT NULL,
    UnitsDelivered   INT           NOT NULL,
    UnitsDiscarded   INT           NOT NULL,
    Revenue          DECIMAL(10,2) NOT NULL
);


/* ------------------------------------------------------------
   PART 2 — ADD PRIMARY KEY CONSTRAINTS
   Run this only after every CREATE TABLE above has succeeded.
   ------------------------------------------------------------ */

ALTER TABLE DimDate               ADD CONSTRAINT PK_DimDate PRIMARY KEY NONCLUSTERED (DateKey) NOT ENFORCED;
ALTER TABLE DimFarm                ADD CONSTRAINT PK_DimFarm PRIMARY KEY NONCLUSTERED (FarmKey) NOT ENFORCED;
ALTER TABLE DimProduct             ADD CONSTRAINT PK_DimProduct PRIMARY KEY NONCLUSTERED (ProductKey) NOT ENFORCED;
ALTER TABLE DimDistributionCenter  ADD CONSTRAINT PK_DimDistributionCenter PRIMARY KEY NONCLUSTERED (DCKey) NOT ENFORCED;
ALTER TABLE DimCustomer            ADD CONSTRAINT PK_DimCustomer PRIMARY KEY NONCLUSTERED (CustomerKey) NOT ENFORCED;
ALTER TABLE DimTruck               ADD CONSTRAINT PK_DimTruck PRIMARY KEY NONCLUSTERED (TruckKey) NOT ENFORCED;

ALTER TABLE FactHarvestLot         ADD CONSTRAINT PK_FactHarvestLot PRIMARY KEY NONCLUSTERED (LotKey) NOT ENFORCED;
ALTER TABLE FactProductionBatch    ADD CONSTRAINT PK_FactProductionBatch PRIMARY KEY NONCLUSTERED (BatchKey) NOT ENFORCED;
ALTER TABLE FactShipment           ADD CONSTRAINT PK_FactShipment PRIMARY KEY NONCLUSTERED (ShipmentKey) NOT ENFORCED;
ALTER TABLE FactSensorReading      ADD CONSTRAINT PK_FactSensorReading PRIMARY KEY NONCLUSTERED (ReadingKey) NOT ENFORCED;
ALTER TABLE FactQualityEvent       ADD CONSTRAINT PK_FactQualityEvent PRIMARY KEY NONCLUSTERED (EventKey) NOT ENFORCED;
ALTER TABLE FactSales              ADD CONSTRAINT PK_FactSales PRIMARY KEY NONCLUSTERED (SalesKey) NOT ENFORCED;


/* ------------------------------------------------------------
   PART 3 — ADD FOREIGN KEY CONSTRAINTS
   These reference other tables, so they must come after every
   table (and every PK, which a FK must point to) already exists.
   ------------------------------------------------------------ */

-- FactHarvestLot
ALTER TABLE FactHarvestLot ADD CONSTRAINT FK_HarvestLot_Farm    FOREIGN KEY (FarmKey) REFERENCES DimFarm(FarmKey) NOT ENFORCED;
ALTER TABLE FactHarvestLot ADD CONSTRAINT FK_HarvestLot_Product FOREIGN KEY (ProductKey) REFERENCES DimProduct(ProductKey) NOT ENFORCED;
ALTER TABLE FactHarvestLot ADD CONSTRAINT FK_HarvestLot_Date    FOREIGN KEY (HarvestDateKey) REFERENCES DimDate(DateKey) NOT ENFORCED;

-- FactProductionBatch
ALTER TABLE FactProductionBatch ADD CONSTRAINT FK_Batch_Lot     FOREIGN KEY (LotKey) REFERENCES FactHarvestLot(LotKey) NOT ENFORCED;
ALTER TABLE FactProductionBatch ADD CONSTRAINT FK_Batch_Product FOREIGN KEY (ProductKey) REFERENCES DimProduct(ProductKey) NOT ENFORCED;
ALTER TABLE FactProductionBatch ADD CONSTRAINT FK_Batch_Date    FOREIGN KEY (ProductionDateKey) REFERENCES DimDate(DateKey) NOT ENFORCED;

-- FactShipment
ALTER TABLE FactShipment ADD CONSTRAINT FK_Shipment_Batch     FOREIGN KEY (BatchKey) REFERENCES FactProductionBatch(BatchKey) NOT ENFORCED;
ALTER TABLE FactShipment ADD CONSTRAINT FK_Shipment_DC         FOREIGN KEY (DCKey) REFERENCES DimDistributionCenter(DCKey) NOT ENFORCED;
ALTER TABLE FactShipment ADD CONSTRAINT FK_Shipment_Truck      FOREIGN KEY (TruckKey) REFERENCES DimTruck(TruckKey) NOT ENFORCED;
ALTER TABLE FactShipment ADD CONSTRAINT FK_Shipment_Customer   FOREIGN KEY (CustomerKey) REFERENCES DimCustomer(CustomerKey) NOT ENFORCED;
ALTER TABLE FactShipment ADD CONSTRAINT FK_Shipment_ShipDate   FOREIGN KEY (ShipDateKey) REFERENCES DimDate(DateKey) NOT ENFORCED;
ALTER TABLE FactShipment ADD CONSTRAINT FK_Shipment_DelivDate  FOREIGN KEY (DeliveryDateKey) REFERENCES DimDate(DateKey) NOT ENFORCED;

-- FactSensorReading
ALTER TABLE FactSensorReading ADD CONSTRAINT FK_Reading_Truck    FOREIGN KEY (TruckKey) REFERENCES DimTruck(TruckKey) NOT ENFORCED;
ALTER TABLE FactSensorReading ADD CONSTRAINT FK_Reading_Shipment FOREIGN KEY (ShipmentKey) REFERENCES FactShipment(ShipmentKey) NOT ENFORCED;
ALTER TABLE FactSensorReading ADD CONSTRAINT FK_Reading_Date     FOREIGN KEY (ReadingDateKey) REFERENCES DimDate(DateKey) NOT ENFORCED;

-- FactQualityEvent
ALTER TABLE FactQualityEvent ADD CONSTRAINT FK_QualityEvent_Lot  FOREIGN KEY (LotKey) REFERENCES FactHarvestLot(LotKey) NOT ENFORCED;
ALTER TABLE FactQualityEvent ADD CONSTRAINT FK_QualityEvent_Date FOREIGN KEY (EventDateKey) REFERENCES DimDate(DateKey) NOT ENFORCED;

-- FactSales
ALTER TABLE FactSales ADD CONSTRAINT FK_Sales_Customer FOREIGN KEY (CustomerKey) REFERENCES DimCustomer(CustomerKey) NOT ENFORCED;
ALTER TABLE FactSales ADD CONSTRAINT FK_Sales_Product  FOREIGN KEY (ProductKey) REFERENCES DimProduct(ProductKey) NOT ENFORCED;
ALTER TABLE FactSales ADD CONSTRAINT FK_Sales_Date     FOREIGN KEY (DateKey) REFERENCES DimDate(DateKey) NOT ENFORCED;
