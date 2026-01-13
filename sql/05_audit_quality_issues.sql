Use Omexom_Property;
GO
--identify Bronze records did not load into the silver layer
--classify the reason for rejection based on Silver rules

INSERT INTO Audit.DataQualityIssues (
    SourceTable,
    property_id,
    [month],
    price,
    bedrooms,
    IssueType,
    IssueDetail
)
SELECT
    'Bronze.RawHousePrice' AS SourceTable,
    b.property_id,
    b.[month],
    b.price,
    b.bedrooms,

    CASE
        WHEN TRY_CONVERT(INT, NULLIF(LTRIM(RTRIM(b.property_id)), '')) IS NULL
            THEN 'InvalidPropertyID'
        WHEN TRY_CONVERT(DATE, NULLIF(LTRIM(RTRIM(b.[month])), '') + '-01') IS NULL
            THEN 'InvalidMonth'
        WHEN TRY_CONVERT(DECIMAL(18,2), NULLIF(LTRIM(RTRIM(b.price)), '')) IS NULL
             OR TRY_CONVERT(DECIMAL(18,2), NULLIF(LTRIM(RTRIM(b.price)), '')) <= 0
            THEN 'InvalidPrice'
        WHEN TRY_CONVERT(INT, NULLIF(LTRIM(RTRIM(b.bedrooms)), '')) IS NULL
            THEN 'InvalidBedrooms'
        ELSE 'OtherDQIssue'
    END AS IssueType,

    'Record failed Silver-layer validation and was not loaded' AS IssueDetail
FROM Bronze.RawHousePrice b
LEFT JOIN Silver.HousePriceTimeSeries s
    ON TRY_CONVERT(INT, b.property_id) = s.property_id
   AND TRY_CONVERT(DATE, b.[month] + '-01') = s.[month]
WHERE s.property_id IS NULL;
