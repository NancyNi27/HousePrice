-- ============================================================
-- Bronze Layer Validation
-- Purpose: Basic sanity checks after raw data load
-- Database: Omexom_Property
-- ============================================================

USE Omexom_Property;
GO

-- Row count check
SELECT COUNT(*) AS TotalRows
FROM Bronze.RawHousePrice;

-- Uniqueness check (property-level)
SELECT
    COUNT(DISTINCT property_id) AS UniqueProperties,
    COUNT(*) AS TotalRows
FROM Bronze.RawHousePrice;

-- Month coverage check
SELECT
    MIN([month]) AS FirstMonth,
    MAX([month]) AS LastMonth,
    COUNT(DISTINCT [month]) AS UniqueMonths
FROM Bronze.RawHousePrice;

-- NULL value check for key columns
SELECT
    SUM(CASE WHEN property_id IS NULL THEN 1 ELSE 0 END) AS Null_PropertyID,
    SUM(CASE WHEN [month] IS NULL THEN 1 ELSE 0 END) AS Null_Month,
    SUM(CASE WHEN [price] IS NULL THEN 1 ELSE 0 END) AS Null_Price,
    SUM(CASE WHEN bedrooms IS NULL THEN 1 ELSE 0 END) AS Null_Bedrooms
FROM Bronze.RawHousePrice;

-- Sample data preview
SELECT TOP 10 *
FROM Bronze.RawHousePrice
ORDER BY property_id, [month];
GO
