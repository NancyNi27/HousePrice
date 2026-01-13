-- Bronze rows that did NOT make it into Silver
Use Omexom_Property;
Go

WITH RejectedRows AS (
    SELECT b.*
    FROM Bronze.RawHousePrice b
    LEFT JOIN Silver.HousePriceTimeSeries s
        ON TRY_CONVERT(INT, b.property_id) = s.property_id
       AND TRY_CONVERT(DATE, b.[month] + '-01') = s.[month]
    WHERE s.property_id IS NULL
)
SELECT COUNT(*) AS RejectedRowCount
FROM RejectedRows;
