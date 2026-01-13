/*
============================================================
Script: 04_GoldLayer.sql
Author: Nancy
Date: 2026-01-08
Purpose: Build Gold star schema for analytics (idempotent)
  - Gold.DimDate
  - Gold.DimHouse
  - Gold.FactAverageHousePrice (property-level aggregate fact)
============================================================
*/

USE Omexom_Property;
GO

-- Ensure Gold schema exists
IF SCHEMA_ID('Gold') IS NULL
    EXEC('CREATE SCHEMA Gold AUTHORIZATION dbo;');
GO

PRINT 'Creating Gold Layer - Star Schema...';
GO

/*============================================================
  Part 0: Drop in correct dependency order (Fact -> Dims)
============================================================*/

IF OBJECT_ID('Gold.FactAverageHousePrice', 'U') IS NOT NULL
    DROP TABLE Gold.FactAverageHousePrice;
GO

IF OBJECT_ID('Gold.DimHouse', 'U') IS NOT NULL
    DROP TABLE Gold.DimHouse;
GO

IF OBJECT_ID('Gold.DimDate', 'U') IS NOT NULL
    DROP TABLE Gold.DimDate;
GO


/*============================================================
  Part 1: DimDate
============================================================*/

CREATE TABLE Gold.DimDate (
    DateSK       INT         NOT NULL PRIMARY KEY,   -- YYYYMMDD
    [Date]       DATE        NOT NULL UNIQUE,
    [Year]       INT         NOT NULL,
    Quarter      TINYINT     NOT NULL,
    [Month]      TINYINT     NOT NULL,
    MonthName    VARCHAR(20) NOT NULL,
    MonthYear    CHAR(7)     NOT NULL,                -- YYYY-MM
    DayOfMonth   TINYINT     NOT NULL,
    DayOfWeek    TINYINT     NOT NULL,                -- 1=Mon ... 7=Sun (DATEFIRST independent)
    DayName      VARCHAR(20) NOT NULL,
    IsWeekend    BIT         NOT NULL,
    CreatedDate  DATETIME    NOT NULL DEFAULT GETDATE()
);
GO

CREATE INDEX IX_Gold_DimDate_Date       ON Gold.DimDate([Date]);
CREATE INDEX IX_Gold_DimDate_YearMonth  ON Gold.DimDate([Year], [Month]);
GO

DECLARE @StartDate DATE, @EndDate DATE;

SELECT
    @StartDate = MIN([month]),
    @EndDate   = MAX([month])
FROM Silver.HousePriceTimeSeries;

IF @StartDate IS NULL SET @StartDate = '2023-01-01';
IF @EndDate   IS NULL SET @EndDate   = '2026-12-31';

;WITH DateRange AS (
    SELECT @StartDate AS [Date]
    UNION ALL
    SELECT DATEADD(DAY, 1, [Date])
    FROM DateRange
    WHERE [Date] < @EndDate
)
INSERT INTO Gold.DimDate (
    DateSK, [Date], [Year], Quarter, [Month],
    MonthName, MonthYear, DayOfMonth, DayOfWeek, DayName, IsWeekend
)
SELECT
    YEAR([Date]) * 10000 + MONTH([Date]) * 100 + DAY([Date]) AS DateSK,
    [Date],
    YEAR([Date]) AS [Year],
    DATEPART(QUARTER, [Date]) AS Quarter,
    MONTH([Date]) AS [Month],
    DATENAME(MONTH, [Date]) AS MonthName,
    CONVERT(CHAR(7), [Date], 126) AS MonthYear,
    DAY([Date]) AS DayOfMonth,

    ((DATEDIFF(DAY, '19000101', [Date]) + 1) % 7) + 1 AS DayOfWeek,
    DATENAME(WEEKDAY, [Date]) AS DayName,
    CASE WHEN (((DATEDIFF(DAY, '19000101', [Date]) + 1) % 7) + 1) IN (6, 7) THEN 1 ELSE 0 END AS IsWeekend
FROM DateRange
OPTION (MAXRECURSION 0);
GO

PRINT 'DimDate created and populated.';
GO


/*============================================================
  Part 2: DimHouse
============================================================*/

CREATE TABLE Gold.DimHouse (
    HouseSK           INT IDENTITY(1,1) PRIMARY KEY,
    property_id       INT NOT NULL,
    area              INT NULL,
    bedrooms          INT NULL,
    bathrooms         INT NULL,
    stories           INT NULL,
    mainroad          BIT NULL,
    guestroom         BIT NULL,
    basement          BIT NULL,
    hotwaterheating   BIT NULL,
    airconditioning   BIT NULL,
    parking           INT NULL,
    prefarea          BIT NULL,
    furnishingstatus  INT NULL,
    furnishing_desc   VARCHAR(50) NULL,
    EffectiveDate     DATE NULL,
    EndDate           DATE NULL,
    IsCurrent         BIT  NOT NULL DEFAULT 1,
    CreatedDate       DATETIME NOT NULL DEFAULT GETDATE()
);
GO

CREATE INDEX IX_Gold_DimHouse_PropertyID      ON Gold.DimHouse(property_id);
CREATE INDEX IX_Gold_DimHouse_PropertyCurrent ON Gold.DimHouse(property_id, IsCurrent);
GO

INSERT INTO Gold.DimHouse (
    property_id, area, bedrooms, bathrooms, stories,
    mainroad, guestroom, basement, hotwaterheating, airconditioning,
    parking, prefarea, furnishingstatus, furnishing_desc,
    EffectiveDate, EndDate, IsCurrent
)
SELECT
    property_id, area, bedrooms, bathrooms, stories,
    mainroad, guestroom, basement, hotwaterheating, airconditioning,
    parking, prefarea, furnishingstatus,
    CASE furnishingstatus
        WHEN 0 THEN 'Unfurnished'
        WHEN 1 THEN 'Semi-furnished'
        WHEN 2 THEN 'Furnished'
        ELSE 'Unknown'
    END AS furnishing_desc,
    EffectiveDate, EndDate,
    ISNULL(IsCurrent, 1) AS IsCurrent
FROM Silver.Houses_SCD2;
GO

PRINT 'DimHouse created and populated.';
GO


/*============================================================
  Part 3: FactAverageHousePrice
============================================================*/

CREATE TABLE Gold.FactAverageHousePrice (
    FactID            INT IDENTITY(1,1) PRIMARY KEY,
    HouseSK           INT NOT NULL,
    FirstDateSK       INT NULL,                 -- DateSK of first observed month
    AvgPrice          DECIMAL(18,2) NULL,
    MinPrice          DECIMAL(18,2) NULL,
    MaxPrice          DECIMAL(18,2) NULL,
    StdDevPrice       DECIMAL(18,2) NULL,
    PriceCount        INT NULL,
    FirstRecordDate   DATE NULL,
    LastRecordDate    DATE NULL,
    TotalMonths       INT NULL,
    CreatedDate       DATETIME NOT NULL DEFAULT GETDATE(),

    CONSTRAINT FK_Fact_DimHouse FOREIGN KEY (HouseSK)     REFERENCES Gold.DimHouse(HouseSK),
    CONSTRAINT FK_Fact_DimDate  FOREIGN KEY (FirstDateSK) REFERENCES Gold.DimDate(DateSK)
);
GO

CREATE INDEX IX_Gold_Fact_HouseSK      ON Gold.FactAverageHousePrice(HouseSK);
CREATE INDEX IX_Gold_Fact_FirstDateSK  ON Gold.FactAverageHousePrice(FirstDateSK);
GO

INSERT INTO Gold.FactAverageHousePrice (
    HouseSK, FirstDateSK, AvgPrice, MinPrice, MaxPrice, StdDevPrice, PriceCount,
    FirstRecordDate, LastRecordDate, TotalMonths
)
SELECT
    dh.HouseSK,
    YEAR(MIN(ts.[month])) * 10000 + MONTH(MIN(ts.[month])) * 100 + DAY(MIN(ts.[month])) AS FirstDateSK,
    AVG(ts.price)               AS AvgPrice,
    MIN(ts.price)               AS MinPrice,
    MAX(ts.price)               AS MaxPrice,
    STDEV(ts.price)             AS StdDevPrice,
    COUNT(*)                    AS PriceCount,
    MIN(ts.[month])             AS FirstRecordDate,
    MAX(ts.[month])             AS LastRecordDate,
    COUNT(DISTINCT ts.[month])  AS TotalMonths
FROM Silver.HousePriceTimeSeries ts
JOIN Gold.DimHouse dh
    ON ts.property_id = dh.property_id
   AND dh.IsCurrent = 1
GROUP BY dh.HouseSK;
GO

PRINT 'FactAverageHousePrice created and populated.';
GO


/*============================================================
  Part 4: Validations
============================================================*/

SELECT 'DimDate' AS TableName, COUNT(*) AS TotalRows FROM Gold.DimDate
UNION ALL
SELECT 'DimHouse', COUNT(*) FROM Gold.DimHouse
UNION ALL
SELECT 'FactAverageHousePrice', COUNT(*) FROM Gold.FactAverageHousePrice;
GO

SELECT 'Orphan HouseSK' AS CheckType, COUNT(*) AS IssueCount
FROM Gold.FactAverageHousePrice f
LEFT JOIN Gold.DimHouse h ON f.HouseSK = h.HouseSK
WHERE h.HouseSK IS NULL
UNION ALL
SELECT 'Orphan FirstDateSK', COUNT(*)
FROM Gold.FactAverageHousePrice f
LEFT JOIN Gold.DimDate d ON f.FirstDateSK = d.DateSK
WHERE d.DateSK IS NULL;
GO

SELECT TOP 10
    dh.property_id,
    dh.bedrooms,
    dh.bathrooms,
    dh.area,
    dh.furnishing_desc,
    f.AvgPrice,
    f.MinPrice,
    f.MaxPrice,
    f.TotalMonths,
    d.[Year]  AS FirstRecordYear,
    d.[Month] AS FirstRecordMonth
FROM Gold.FactAverageHousePrice AS f
INNER JOIN Gold.DimHouse AS dh
    ON f.HouseSK = dh.HouseSK
LEFT JOIN Gold.DimDate AS d
    ON f.FirstDateSK = d.DateSK
ORDER BY f.AvgPrice DESC;
GO

