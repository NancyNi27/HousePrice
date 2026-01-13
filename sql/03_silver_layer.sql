/*
============================================================
Script: 03_SilverLayer.sql
Author: Nancy
Date: 2026-01-08
Purpose:
  - Create Silver tables:
      1) Silver.HousePriceTimeSeries (cleaned time series)
      2) Silver.Houses_SCD2 (initial Type-2 style snapshot, 1 current row per property)
  - Create and run loader procedure: Silver.usp_LoadSilverLayer
============================================================
*/

USE Omexom_Property;
GO

/*============================================================
  Part 0: Safety checks
============================================================*/
IF SCHEMA_ID('Silver') IS NULL
BEGIN
    EXEC('CREATE SCHEMA Silver AUTHORIZATION dbo;');
END
GO

IF SCHEMA_ID('Audit') IS NULL
BEGIN
    EXEC('CREATE SCHEMA Audit AUTHORIZATION dbo;');
END
GO

/*============================================================
  Part 1: Create tables
============================================================*/

-- 1.1 Time series table
IF OBJECT_ID('Silver.HousePriceTimeSeries', 'U') IS NOT NULL
    DROP TABLE Silver.HousePriceTimeSeries;
GO

CREATE TABLE Silver.HousePriceTimeSeries (
    TimeSeriesID       INT IDENTITY(1,1) PRIMARY KEY,
    property_id        INT           NOT NULL,
    [month]            DATE          NOT NULL,
    price              DECIMAL(18,2) NOT NULL,
    area               INT           NULL,
    bedrooms           INT           NOT NULL,
    bathrooms          INT           NULL,
    stories            INT           NULL,
    mainroad           BIT           NULL,
    guestroom          BIT           NULL,
    basement           BIT           NULL,
    hotwaterheating    BIT           NULL,
    airconditioning    BIT           NULL,
    parking            INT           NULL,
    prefarea           BIT           NULL,
    furnishingstatus   INT           NULL,
    CreatedDate        DATETIME      DEFAULT GETDATE(),

    CONSTRAINT CHK_Silver_Price_Positive  CHECK (price > 0),
    CONSTRAINT CHK_Silver_Bedrooms_NonNeg CHECK (bedrooms >= 0)
);
GO

CREATE INDEX IX_Silver_TS_PropertyMonth ON Silver.HousePriceTimeSeries(property_id, [month]);
CREATE INDEX IX_Silver_TS_Month         ON Silver.HousePriceTimeSeries([month]);
GO

-- 1.2 Houses SCD2 (initial snapshot: latest row per property)
IF OBJECT_ID('Silver.Houses_SCD2', 'U') IS NOT NULL
    DROP TABLE Silver.Houses_SCD2;
GO

CREATE TABLE Silver.Houses_SCD2 (
    HouseKey           INT IDENTITY(1,1) PRIMARY KEY,
    property_id        INT      NOT NULL,
    area               INT      NULL,
    bedrooms           INT      NULL,
    bathrooms          INT      NULL,
    stories            INT      NULL,
    mainroad           BIT      NULL,
    guestroom          BIT      NULL,
    basement           BIT      NULL,
    hotwaterheating    BIT      NULL,
    airconditioning    BIT      NULL,
    parking            INT      NULL,
    prefarea           BIT      NULL,
    furnishingstatus   INT      NULL,

    EffectiveDate      DATE     NOT NULL,
    EndDate            DATE     NULL,
    IsCurrent          BIT      NOT NULL DEFAULT 1,
    CreatedDate        DATETIME DEFAULT GETDATE()
);
GO

CREATE INDEX IX_Silver_SCD2_PropertyID      ON Silver.Houses_SCD2(property_id);
CREATE INDEX IX_Silver_SCD2_PropertyCurrent ON Silver.Houses_SCD2(property_id, IsCurrent);
GO

/*============================================================
  Part 2: Create loader procedure
============================================================*/

IF OBJECT_ID('Silver.usp_LoadSilverLayer', 'P') IS NOT NULL
    DROP PROCEDURE Silver.usp_LoadSilverLayer;
GO

CREATE PROCEDURE Silver.usp_LoadSilverLayer
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @StartTime    DATETIME = GETDATE();
    DECLARE @EndTime      DATETIME;
    DECLARE @LogID        INT = NULL;
    DECLARE @RowsTS       INT = 0;
    DECLARE @RowsSCD2     INT = 0;
    DECLARE @ErrorMessage NVARCHAR(MAX);

    BEGIN TRY
        -- ETL Log start
        INSERT INTO Audit.ETLLog (SchemaName, TableName, ProcedureName, StartTime, Status)
        VALUES ('Silver', 'HousePriceTimeSeries,Houses_SCD2', 'Silver.usp_LoadSilverLayer', @StartTime, 'Running');

        SET @LogID = SCOPE_IDENTITY();

        /*------------------------------
          Step 1: Load TimeSeries
        ------------------------------*/
        TRUNCATE TABLE Silver.HousePriceTimeSeries;

        INSERT INTO Silver.HousePriceTimeSeries (
            property_id, [month], price, area, bedrooms, bathrooms, stories,
            mainroad, guestroom, basement, hotwaterheating, airconditioning,
            parking, prefarea, furnishingstatus
        )
        SELECT
            TRY_CONVERT(INT, NULLIF(LTRIM(RTRIM(property_id)), '')) AS property_id,
            TRY_CONVERT(DATE, NULLIF(LTRIM(RTRIM([month])), '') + '-01') AS [month],
            TRY_CONVERT(DECIMAL(18,2), NULLIF(LTRIM(RTRIM(price)), '')) AS price,
            TRY_CONVERT(INT, NULLIF(LTRIM(RTRIM(area)), '')) AS area,
            TRY_CONVERT(INT, NULLIF(LTRIM(RTRIM(bedrooms)), '')) AS bedrooms,
            TRY_CONVERT(INT, NULLIF(LTRIM(RTRIM(bathrooms)), '')) AS bathrooms,
            TRY_CONVERT(INT, NULLIF(LTRIM(RTRIM(stories)), '')) AS stories,

            -- BIT columns: expect 0/1, True/False may fail -> becomes NULL (acceptable in Silver)
            TRY_CONVERT(BIT, NULLIF(LTRIM(RTRIM(mainroad)), '')) AS mainroad,
            TRY_CONVERT(BIT, NULLIF(LTRIM(RTRIM(guestroom)), '')) AS guestroom,
            TRY_CONVERT(BIT, NULLIF(LTRIM(RTRIM(basement)), '')) AS basement,
            TRY_CONVERT(BIT, NULLIF(LTRIM(RTRIM(hotwaterheating)), '')) AS hotwaterheating,
            TRY_CONVERT(BIT, NULLIF(LTRIM(RTRIM(airconditioning)), '')) AS airconditioning,

            TRY_CONVERT(INT, NULLIF(LTRIM(RTRIM(parking)), '')) AS parking,
            TRY_CONVERT(BIT, NULLIF(LTRIM(RTRIM(prefarea)), '')) AS prefarea,
            TRY_CONVERT(INT, NULLIF(LTRIM(RTRIM(furnishingstatus)), '')) AS furnishingstatus
        FROM Bronze.RawHousePrice
        WHERE
            TRY_CONVERT(INT, NULLIF(LTRIM(RTRIM(property_id)), '')) IS NOT NULL
            AND TRY_CONVERT(DATE, NULLIF(LTRIM(RTRIM([month])), '') + '-01') IS NOT NULL
            AND TRY_CONVERT(DECIMAL(18,2), NULLIF(LTRIM(RTRIM(price)), '')) > 0
            AND TRY_CONVERT(INT, NULLIF(LTRIM(RTRIM(bedrooms)), '')) IS NOT NULL;

        SET @RowsTS = @@ROWCOUNT;

        /*------------------------------
          Step 2: Load Houses_SCD2 (initial latest snapshot)
        ------------------------------*/
        TRUNCATE TABLE Silver.Houses_SCD2;

        ;WITH LatestPerProperty AS (
            SELECT
                property_id, area, bedrooms, bathrooms, stories,
                mainroad, guestroom, basement, hotwaterheating, airconditioning,
                parking, prefarea, furnishingstatus,
                [month],
                ROW_NUMBER() OVER (
                    PARTITION BY property_id
                    ORDER BY [month] DESC, TimeSeriesID DESC
                ) AS rn
            FROM Silver.HousePriceTimeSeries
        )
        INSERT INTO Silver.Houses_SCD2 (
            property_id, area, bedrooms, bathrooms, stories,
            mainroad, guestroom, basement, hotwaterheating, airconditioning,
            parking, prefarea, furnishingstatus,
            EffectiveDate, EndDate, IsCurrent
        )
        SELECT
            property_id, area, bedrooms, bathrooms, stories,
            mainroad, guestroom, basement, hotwaterheating, airconditioning,
            parking, prefarea, furnishingstatus,
            [month] AS EffectiveDate,
            NULL    AS EndDate,
            1       AS IsCurrent
        FROM LatestPerProperty
        WHERE rn = 1;

        SET @RowsSCD2 = @@ROWCOUNT;

        -- ETL Log success
        SET @EndTime = GETDATE();

        UPDATE Audit.ETLLog
        SET EndTime = @EndTime,
            RowsAffected = @RowsTS + @RowsSCD2,
            Status = 'Success'
        WHERE LogID = @LogID;

        PRINT 'Silver load completed. TimeSeries rows: ' + CAST(@RowsTS AS VARCHAR(20))
            + ', SCD2 rows: ' + CAST(@RowsSCD2 AS VARCHAR(20));
    END TRY
    BEGIN CATCH
        SET @ErrorMessage = ERROR_MESSAGE();

        IF @LogID IS NOT NULL
        BEGIN
            UPDATE Audit.ETLLog
            SET EndTime = GETDATE(),
                Status = 'Failed',
                ErrorMessage = @ErrorMessage
            WHERE LogID = @LogID;
        END;

        ;THROW;  -- safe in SQL Server 2019, semicolon protects parsing
    END CATCH
END;
GO

/*============================================================
  Part 3: Execute load + validations
============================================================*/

EXEC Silver.usp_LoadSilverLayer;
GO

-- Validation: row counts
SELECT
    COUNT(*) AS TimeSeriesRows,
    COUNT(DISTINCT property_id) AS TimeSeriesUniqueProperties,
    COUNT(DISTINCT [month]) AS TimeSeriesUniqueMonths
FROM Silver.HousePriceTimeSeries;

SELECT
    COUNT(*) AS SCD2Rows,
    COUNT(DISTINCT property_id) AS SCD2UniqueProperties,
    SUM(CASE WHEN IsCurrent = 1 THEN 1 ELSE 0 END) AS CurrentRows
FROM Silver.Houses_SCD2;

-- Validation: basic null/invalid checks
SELECT
    SUM(CASE WHEN price <= 0 THEN 1 ELSE 0 END) AS InvalidPrice,
    SUM(CASE WHEN bedrooms < 0 THEN 1 ELSE 0 END) AS InvalidBedrooms
FROM Silver.HousePriceTimeSeries;
GO
